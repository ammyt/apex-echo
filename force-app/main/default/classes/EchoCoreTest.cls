@IsTest
private class EchoCoreTest {
    @TestSetup static void registryAccess() {
        grantSets(new Set<String>{'Echo_Registry_Admin','Echo_Registry_Deployer'});
    }
    private static void grantSets(Set<String> names) {
        Id actorId=UserInfo.getUserId();
        Set<Id> assigned=new Set<Id>();
        for (PermissionSetAssignment item:[SELECT PermissionSetId FROM PermissionSetAssignment WHERE AssigneeId=:actorId])
            assigned.add(item.PermissionSetId);
        List<PermissionSetAssignment> missing=new List<PermissionSetAssignment>();
        for (PermissionSet ps:[SELECT Id FROM PermissionSet WHERE Name IN :names AND NamespacePrefix=null]) {
            if (!assigned.contains(ps.Id)) missing.add(new PermissionSetAssignment(AssigneeId=actorId,PermissionSetId=ps.Id));
        }
        if (!missing.isEmpty()) insert missing;
    }

    private static EchoAction__mdt draft() {
        return new EchoAction__mdt(DeveloperName='EchoUnit'+EncodingUtil.convertToHex(Crypto.generateAesKey(128)).left(16),
            MasterLabel='Test validation',ObjectName__c='Account',Operation__c='UPDATE',
            Stage__c='VALIDATION',ActionType__c='VALIDATION',Active__c=true,ExecutionOrder__c=10,
            Formula__c='Name = "Blocked"',ErrorMessage__c='Blocked',ErrorField__c='Name');
    }
    private static void rejects(List<EchoAction__mdt> changes,List<EchoAction__mdt> baseline,String reason) {
        try {
            EchoAdmin.prepare(changes,baseline);
            Assert.fail('Accepted invalid registry change');
        } catch (EchoEngine.ConfigurationException ex) {
            Assert.isTrue(ex.getMessage().contains(reason),ex.getMessage());
        }
    }
    @IsTest static void prepareRegistryChanges() {
        EchoAction__mdt row=draft();
        List<EchoAction__mdt> emptyRows=new List<EchoAction__mdt>();
        List<EchoAction__mdt> changes=new List<EchoAction__mdt>{row};
        List<Metadata.CustomMetadata> prepared=EchoAdmin.prepare(changes,emptyRows);
        Assert.areEqual(1,prepared.size());
        Assert.areEqual('EchoAction.'+row.DeveloperName,prepared[0].fullName);
        Assert.areEqual(row.MasterLabel,prepared[0].label);
        Map<String,Object> fields=new Map<String,Object>();
        for (Metadata.CustomMetadataValue item:prepared[0].values) fields.put(item.field,item.value);
        Assert.areEqual(row.Formula__c,fields.get('Formula__c'));
        Assert.areEqual(true,fields.get('Active__c'));
        Assert.isFalse(fields.containsKey('FlowName__c'));
        rejects(emptyRows,emptyRows,'1 to 50');
        rejects(changes,changes,'Reload');
        rejects(new List<EchoAction__mdt>{row,row},emptyRows,'duplicate');
        row.ExecutionOrder__c=-1;
        rejects(changes,emptyRows,'integer');
    }
    @IsTest static void adminEndpoints() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            Assert.areEqual(EchoAction__mdt.getAll().size(),EchoAdmin.listActions().size());
            Assert.isTrue(JSON.deserializeUntyped(EchoAdmin.registryHealth()) instanceof Map<String,Object>);
            Assert.isTrue(EchoAdmin.validateDraft(JSON.serialize(draft())).contains('passed'));
            try {
                EchoAdmin.validateDraft('{}');
                Assert.fail('Invalid draft');
            } catch (AuraHandledException ex) {
                Assert.isTrue(ex.getMessage().contains('Invalid action'),ex.getMessage());
            }
            // Empty changes fail before Metadata.Operations can enqueue a deployment.
            try {
                EchoAdmin.deployRegistry('[]','[]');
                Assert.fail('Empty deployment');
            } catch (AuraHandledException ex) {
                Assert.isTrue(ex.getMessage().contains('1 to 50'),ex.getMessage());
            }
        }
    }

    private static EchoRead.Request requestFor(List<SObject> rows,String fields) {
        EchoRead.Request req=new EchoRead.Request();
        req.records=rows;
        req.fields=fields;
        return req;
    }
    @IsTest static void batchedReads() {
        Echo db=Echo.start();
        try {
            Account a=new Account(Name='First'), b=new Account(Name='Second');
            db.insertRecords(new List<Account>{a,b});
            EchoRead.Request one=requestFor(new List<SObject>{b,a,b},'Id, Name');
            EchoRead.Request two=requestFor(new List<SObject>{a},'Id, Name');
            List<EchoRead.Response> results=EchoRead.readRows(new List<EchoRead.Request>{one,two});
            Assert.areEqual(2,results.size());
            Assert.areEqual(3,results[0].records.size());
            Assert.areEqual('Second',results[0].records[0].get('Name'));
            Assert.areEqual(b.Id,results[0].records[2].Id);
            Assert.areEqual(a.Id,results[1].records[0].Id);
            Assert.isTrue(EchoRead.readRows(new List<EchoRead.Request>()).isEmpty());
            for (EchoRead.Request bad:new List<EchoRead.Request>{
                requestFor(null,'Name'),requestFor(new List<SObject>{new Account()},'Name'),
                requestFor(new List<SObject>{a},'NoSuchFieldEcho')
            }) {
                try {
                    EchoRead.readRows(new List<EchoRead.Request>{bad});
                    Assert.fail('Accepted invalid read');
                } catch (EchoEngine.ConfigurationException ex) { Assert.isNotNull(ex); }
            }
        } finally { db.stop(); }
    }

    private class InterviewDouble implements System.Callable {
        public Object call(String action,Map<String,Object> args) {
            List<Account> rows=(List<Account>)args.get('recordsIn');
            List<Account> prior=(List<Account>)args.get('recordsPrior');
            Assert.areEqual('Current',rows[0].Name);
            Assert.areEqual('Original',prior[0].Name);
            rows[0].Name='Local';
            prior[0].Name='Local';
            Assert.areEqual('Current',EchoFlow.active.rows[0].get('Name'));
            Assert.areEqual('Original',EchoFlow.active.oldRecords[0].get('Name'));
            if (action=='FailWrite') {
                EchoWrite.Request req=new EchoWrite.Request();
                req.operation='INVALID';
                req.records=rows;
                try {
                    EchoFlow.write(new List<EchoWrite.Request>{req});
                } catch (EchoEngine.ConfigurationException handled) {
                    // Simulate a Flow fault connector handling the invocable exception.
                    return null;
                }
            }
            Assert.areEqual('Apply',action);
            EchoFlow.applyChanges(rows,'Name');
            return null;
        }
    }
    @IsTest static void interviewIsolationAndFaults() {
        Echo db=Echo.start();
        try {
            Account prior=new Account(Name='Original');
            db.insertRecords(new List<Account>{prior});
            Account currentRow=new Account(Id=prior.Id,Name='Current');
            EchoContext ctx=new EchoContext('UPDATE','BEFORE',new List<Account>{currentRow},
                new Map<Id,SObject>{prior.Id=>prior});
            EchoAction__mdt action=new EchoAction__mdt(FlowName__c='FailWrite',IncludePrior__c=true);
            try {
                EchoFlow.runInterview(action,ctx,new InterviewDouble());
                Assert.fail('The write failure must survive a handled Flow fault');
            } catch (EchoEngine.ConfigurationException ex) {
                Assert.areEqual('Unsupported operation',ex.getMessage());
            }
            Assert.isNull(EchoFlow.active);
            action.FlowName__c='Apply';
            EchoFlow.runInterview(action,ctx,new InterviewDouble());
            Assert.areEqual('Local',currentRow.Name);
            Assert.areEqual('Original',prior.Name);
            Assert.isNull(EchoFlow.active);
        } finally { db.stop(); }
    }

    private static EchoGetRecords.Request accountRead(String mode) {
        EchoGetRecords.Request req=new EchoGetRecords.Request();
        req.targetObject='Account';
        req.scopeMode='OBJECT';
        req.fields='Id,Name';
        req.executionMode=mode;
        return req;
    }
    @IsTest static void rejectInvalidContexts() {
        Assert.areEqual('UserMode',EchoActionAccess.resolve(null));
        Assert.areEqual('UserMode',EchoActionAccess.resolve(' '));
        Integer queries=Limits.getQueries();
        for (String mode:new List<String>{'SystemModeWithoutSharing','unknown','usermode'}) {
            try {
                EchoGetRecords.run(new List<EchoGetRecords.Request>{accountRead(null),accountRead(mode)});
                Assert.fail('Accepted invalid read context');
            } catch (EchoEngine.ConfigurationException ex) { Assert.isNotNull(ex); }
            EchoCreateRecords.Request a=new EchoCreateRecords.Request();
            a.records=new List<Account>{new Account(Name='Never insert')};
            EchoCreateRecords.Request b=new EchoCreateRecords.Request();
            b.executionMode=mode;
            try {
                EchoCreateRecords.run(new List<EchoCreateRecords.Request>{a,b});
                Assert.fail('Accepted invalid write context');
            } catch (EchoEngine.ConfigurationException ex) { Assert.isNotNull(ex); }
        }
        Assert.areEqual(queries,Limits.getQueries());
        Assert.areEqual(0,Limits.getDmlStatements());
    }
    @IsTest static void actionContextsInMemory() {
        grantSets(new Set<String>{'Echo_System_With_Sharing','Echo_System_Without_Sharing'});
        System.runAs(new User(Id=UserInfo.getUserId())) {
            Echo db=Echo.start();
            try {
                Integer queries=Limits.getQueries(), writes=Limits.getDmlStatements();
                for (String mode:new List<String>{'SystemModeWithSharing','SystemModeWithoutSharing','UserMode'}) {
                    Account a=new Account(Name='First');
                    EchoBeforeSave.Request changeReq=new EchoBeforeSave.Request();
                    changeReq.records=new List<Account>{new Account(Name='Changed')};
                    changeReq.fields='Name';
                    changeReq.executionMode=mode;
                    EchoFlow.active=new EchoContext('INSERT','BEFORE',new List<Account>{a},null);
                    try {
                        EchoBeforeSave.run(new List<EchoBeforeSave.Request>{changeReq});
                    } finally { EchoFlow.active=null; }
                    Assert.areEqual('Changed',a.Name);
                    EchoCreateRecords.Request createReq=new EchoCreateRecords.Request();
                    createReq.records=new List<Account>{a};
                    createReq.executionMode=mode;
                    EchoCreateRecords.run(new List<EchoCreateRecords.Request>{createReq});
                    EchoUpdateRecords.Request edit=new EchoUpdateRecords.Request();
                    edit.executionMode=mode;
                    edit.records=new List<Account>{new Account(Id=a.Id,Name='Updated')};
                    EchoUpdateRecords.run(new List<EchoUpdateRecords.Request>{edit});
                    List<EchoGetRecords.Result> data=EchoGetRecords.run(
                        new List<EchoGetRecords.Request>{accountRead(mode),accountRead(mode)});
                    Assert.areEqual(2,data.size());
                    Assert.areEqual('Updated',data[1].matches[0].get('Name'));
                    EchoDeleteRecords.Request del=new EchoDeleteRecords.Request();
                    del.records=data[0].matches;
                    del.executionMode=mode;
                    EchoDeleteRecords.run(new List<EchoDeleteRecords.Request>{del});
                    Assert.areEqual(0,db.count(Account.SObjectType));
                }
                Assert.areEqual(queries,Limits.getQueries());
                Assert.areEqual(writes,Limits.getDmlStatements());
            } finally { db.stop(); }
        }
    }
}
