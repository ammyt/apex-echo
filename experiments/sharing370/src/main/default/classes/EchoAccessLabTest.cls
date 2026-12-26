@IsTest
private without sharing class EchoAccessLabTest {
    @TestSetup static void setupRows() {
        List<Profile> profiles=[SELECT Id FROM Profile
            WHERE Name='Minimum Access - Salesforce' AND UserLicense.Name='Salesforce'
            WITH SYSTEM_MODE LIMIT 1];
        Assert.isFalse(profiles.isEmpty(),'Lab needs the standard Minimum Access - Salesforce profile.');
        String login='echo.parity.'+EncodingUtil.convertToHex(Crypto.generateAesKey(128))+'@example.invalid';
        User reader=new User(LastName='EchoParityReader',Alias='echoread',Username=login,Email=login,
            EmailEncodingKey='UTF-8',LanguageLocaleKey='en_US',LocaleSidKey='en_US',
            TimeZoneSidKey='Europe/Berlin',ProfileId=profiles[0].Id);
        insert as system reader;
        Id grantId=[SELECT Id FROM PermissionSet WHERE Name='Echo_Parity_Contact_Read'
            AND NamespacePrefix=null WITH SYSTEM_MODE LIMIT 1].Id;
        PermissionSetAssignment assignment=new PermissionSetAssignment(AssigneeId=reader.Id,PermissionSetId=grantId);
        insert as system assignment;
        System.runAs(new User(Id=UserInfo.getUserId())) {
            List<Contact> contacts=new List<Contact>{
                new Contact(LastName='EchoParityOwned',OwnerId=reader.Id),
                new Contact(LastName='EchoParityOther',OwnerId=UserInfo.getUserId())
            };
            insert as system contacts;
        }
    }

    private inherited sharing class Bridge {
        public void checkRows(Id otherId,Set<Id> ids,Boolean broad) {
            EchoParityChecks.verify(otherId,ids,broad);
        }
    }
    private with sharing class Restricted {
        public void invoke(Id otherId,Set<Id> ids,Boolean throughBridge) {
            if (throughBridge) new Bridge().checkRows(otherId,ids,false);
            else EchoParityChecks.verify(otherId,ids,false);
        }
        public Set<Id> fetch(IEchoSelector q) {
            return new Map<Id,Contact>((List<Contact>)q.executeQuery()).keySet();
        }
    }
    private without sharing class Broad {
        public void invoke(Id otherId,Set<Id> ids,Boolean throughBridge) {
            if (throughBridge) new Bridge().checkRows(otherId,ids,true);
            else EchoParityChecks.verify(otherId,ids,true);
        }
        public Set<Id> fetch(IEchoSelector q) {
            return new Map<Id,Contact>((List<Contact>)q.executeQuery()).keySet();
        }
    }
    private static void runCase(String route) {
        Id actorId,otherId;
        Set<Id> ids=new Set<Id>();
        for (Contact row:[SELECT Id,LastName,OwnerId FROM Contact WHERE LastName IN ('EchoParityOwned','EchoParityOther') AND AccountId = null WITH SYSTEM_MODE]) {
            ids.add(row.Id);
            if (row.LastName=='EchoParityOwned') actorId=row.OwnerId;
            else otherId=row.Id;
        }
        Assert.areEqual(2,ids.size(),'Lab requires two Contacts without Accounts. Check Contact automation.');
        Assert.isNotNull(actorId);
        Assert.isNotNull(otherId);
        User actor=[SELECT Id FROM User WHERE Id=:actorId WITH SYSTEM_MODE];
        String hiddenApi;
        if (route=='VALIDATION') {
            System.runAs(actor) { hiddenApi=EchoParityChecks.hiddenField(); }
            Contact secretParent=new Contact(Id=otherId);
            if (hiddenApi=='Birthdate') secretParent.put(hiddenApi,Date.newInstance(1990,1,1));
            else if (hiddenApi=='Email') secretParent.put(hiddenApi,'lab@example.invalid');
            else secretParent.put(hiddenApi,'123456789');
            update as system secretParent;
        }
        if (route=='ACTIONS') {
            List<PermissionSetAssignment> grants=new List<PermissionSetAssignment>();
            for (PermissionSet ps:[SELECT Id FROM PermissionSet WHERE NamespacePrefix=null AND
                Name IN ('Echo_System_With_Sharing','Echo_System_Without_Sharing') WITH SYSTEM_MODE]) {
                grants.add(new PermissionSetAssignment(AssigneeId=actorId,PermissionSetId=ps.Id));
            }
            Assert.areEqual(2,grants.size());
            insert as system grants;
        }
        System.runAs(actor) {
            Schema.DescribeSObjectResult info=Contact.SObjectType.getDescribe();
            Assert.isTrue(info.isAccessible(),'Reader needs Contact read access');
            Assert.isFalse(info.isCreateable() || info.isUpdateable() || info.isDeletable(),'Expected read-only Contact access');
            Set<Id> visible=new Map<Id,Contact>([SELECT Id FROM Contact WHERE Id IN :ids WITH USER_MODE]).keySet();
            Assert.areEqual(1,visible.size(),'The two private Contacts must have different visibility');
            Assert.isFalse(visible.contains(otherId),'Reader unexpectedly sees the other Contact');
            Restricted narrow=new Restricted();
            Broad wide=new Broad();
            if (route=='VALIDATION') {
                checkValidation(otherId,visible,hiddenApi);
            } else if (route=='ACTIONS' || route=='DENIED') {
                checkActions(route,ids,visible);
            } else if (route=='DEFAULT') EchoParityDefault.verify(otherId,ids);
            else if (route=='SWITCH') {
                Set<Id> own=ids.clone();
                own.remove(otherId);
                EchoSelector q=EchoSelector.of('Contact').over('Id,LastName');
                q.filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>ids});
                Integer baseline=Limits.getQueries();
                Assert.areEqual(own,wide.fetch(q));
                Assert.areEqual(ids,wide.fetch(q.systemMode()));
                Assert.areEqual(own,narrow.fetch(q));
                Assert.areEqual(ids,wide.fetch(q));
                Assert.areEqual(own,narrow.fetch(q.userMode()));
                Assert.areEqual(4,Limits.getQueries()-baseline,'One user fill and three native system reads');
            } else if (route=='CACHE') {
                EchoCache.clear();
                EchoCache.resetStats();
                EchoSelector q=EchoSelector.of('Contact').over('Id,LastName');
                q.filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>visible});
                Integer baseline=Limits.getQueries();
                Assert.areEqual(visible,narrow.fetch(q));
                Assert.areEqual(visible,wide.fetch(q.systemMode()));
                Assert.areEqual(visible,narrow.fetch(q));
                Assert.areEqual(2,Limits.getQueries()-baseline);
                Assert.areEqual(1,EchoCache.stats().systemHits);
                String hidden=EchoParityChecks.hiddenField();
                EchoSelector secret=EchoSelector.of('Contact').over('Id,'+hidden);
                secret.filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>visible});
                Assert.areEqual(visible,narrow.fetch(secret.systemMode()));
                Assert.areEqual(visible,wide.fetch(secret));
                Assert.areEqual(2,EchoCache.stats().systemHits);
                Integer afterFill=Limits.getQueries();
                Assert.areEqual(visible,narrow.fetch(q));
                EchoSelector combined=EchoSelector.of('Contact').over('Id,LastName,'+hidden);
                combined.filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>visible});
                Assert.areEqual(visible,wide.fetch(combined.systemMode()));
                Assert.areEqual(afterFill,Limits.getQueries(),'Both previous projections must be reusable');
                Assert.areEqual(2,EchoCache.stats().systemColumnsFetched);
                try {
                    wide.fetch(secret.userMode());
                    Assert.fail('System projection must never populate the user cache');
                } catch (QueryException expected) { Assert.isNotNull(expected); }

                // Reuse a warm projection with an additional ID outside the user's visibility.
                secret.bindParams(new Map<String,Object>{'ids'=>ids});
                Assert.areEqual(visible,narrow.fetch(secret.systemMode()));
                Assert.areEqual(ids,wide.fetch(secret));
                Assert.areEqual(visible,narrow.fetch(secret));
                Assert.areEqual(4,EchoCache.stats().systemHits);
                Assert.areEqual(3,EchoCache.stats().systemBypasses);
            } else if (route.startsWith('WITH_')) narrow.invoke(otherId,ids,route.endsWith('BRIDGE'));
            else wide.invoke(otherId,ids,route.endsWith('BRIDGE'));
        }
    }
    @IsTest static void withSharingCaller() { runCase('WITH_DIRECT'); }
    @IsTest static void withoutSharingCaller() { runCase('WITHOUT_DIRECT'); }
    @IsTest static void noDeclarationCaller() { runCase('DEFAULT'); }
    @IsTest static void inheritedFromWith() { runCase('WITH_BRIDGE'); }
    @IsTest static void inheritedFromWithout() { runCase('WITHOUT_BRIDGE'); }
    @IsTest static void positiveSystemReadsOnly() { runCase('CACHE'); }
    @IsTest static void oneBuilderAcrossCallers() { runCase('SWITCH'); }

    private static Set<Id> readActions(Set<Id> ids,String mode,String fields) {
        EchoGetRecords.Request req=new EchoGetRecords.Request();
        req.targetObject='Contact';
        req.records=new List<Contact>();
        for (Id key:ids) req.records.add(new Contact(Id=key));
        req.sourceField='Id';
        req.matchField='Id';
        req.fields=fields;
        req.executionMode=mode;
        List<SObject> rows=EchoGetRecords.run(new List<EchoGetRecords.Request>{req})[0].matches;
        return new Map<Id,SObject>(rows).keySet();
    }
    private static void checkActions(String route,Set<Id> ids,Set<Id> visible) {
        String narrow='SystemModeWithSharing',wide='SystemModeWithoutSharing';
        if (route=='DENIED') {
            Integer queries=Limits.getQueries(),writes=Limits.getDmlStatements();
            for (String mode:new List<String>{narrow,wide}) {
                try {
                    readActions(ids,mode,'Id');
                    Assert.fail('Unexpected elevated read');
                } catch (EchoEngine.ConfigurationException ex) { Assert.isTrue(ex.getMessage().contains('Missing Echo permission')); }
                EchoCreateRecords.Request req=new EchoCreateRecords.Request();
                req.executionMode=mode;
                req.records=new List<Contact>{new Contact(LastName='Denied')};
                try {
                    EchoCreateRecords.run(new List<EchoCreateRecords.Request>{req});
                    Assert.fail('Unexpected elevated write');
                } catch (EchoEngine.ConfigurationException ex) { Assert.isTrue(ex.getMessage().contains('Missing Echo permission')); }
            }
            Assert.areEqual(queries,Limits.getQueries());
            Assert.areEqual(writes,Limits.getDmlStatements());
            return;
        }
        String hidden='Id,'+EchoParityChecks.hiddenField();
        Assert.areEqual(ids,readActions(ids,wide,hidden));
        Assert.areEqual(visible,readActions(ids,narrow,hidden));
        Assert.areEqual(visible,readActions(ids,null,'Id'));
        Assert.areEqual(ids,readActions(ids,wide,'Id'));
        Assert.areEqual(visible,readActions(ids,'UserMode','Id'));
        try {
            readActions(ids,null,hidden);
            Assert.fail('User read returned a restricted column');
        } catch (EchoEngine.ConfigurationException ex) { Assert.isTrue(ex.getMessage().contains('No read access')); }
        EchoCreateRecords.Request createReq=new EchoCreateRecords.Request();
        Contact row=new Contact(LastName='SystemCreated');
        createReq.records=new List<Contact>{row};
        createReq.executionMode=narrow;
        EchoCreateRecords.run(new List<EchoCreateRecords.Request>{createReq});
        Assert.isNotNull(row.Id);
        EchoDeleteRecords.Request del=new EchoDeleteRecords.Request();
        del.records=createReq.records;
        del.executionMode=wide;
        EchoDeleteRecords.run(new List<EchoDeleteRecords.Request>{del});
        Assert.areEqual(0,[SELECT COUNT() FROM Contact WHERE Id=:row.Id WITH SYSTEM_MODE]);
    }
    @IsTest static void elevatedActions() { runCase('ACTIONS'); }
    @IsTest static void bypassDenied() {
        Id actorId = [SELECT OwnerId FROM Contact WHERE LastName='EchoParityOwned' WITH SYSTEM_MODE LIMIT 1].OwnerId;
        User reader = new User(Id=actorId);
        System.runAs(reader) {
            try {
                EchoAutomation.disable(EchoAutomation.Stage.AFTER);
                Assert.fail('Missing permission accepted');
            } catch (EchoAutomation.BypassException expected) {
                Assert.areEqual('Missing Echo_Bypass_Automation', expected.getMessage());
            }
        }
    }
    @IsTest static void bypassPermissions() {
        Id originalId = UserInfo.getUserId();
        Id actorId = [SELECT OwnerId FROM Contact WHERE LastName='EchoParityOwned' WITH SYSTEM_MODE LIMIT 1].OwnerId;
        User reader = new User(Id=actorId);
        Id grantId = [SELECT Id FROM PermissionSet WHERE Name='Echo_Bypass_Automation'
            AND NamespacePrefix=null WITH SYSTEM_MODE LIMIT 1].Id;
        PermissionSetAssignment grantRow = new PermissionSetAssignment(AssigneeId=actorId,PermissionSetId=grantId);
        insert as system grantRow;
        System.runAs(reader) {
            EchoAutomation handle = EchoAutomation.disable(EchoAutomation.Stage.AFTER);
            try {
                try {
                    EchoAutomation.disable(EchoAutomation.ActionType.VALIDATION);
                    Assert.fail('Validation bypass accepted with only the base permission');
                } catch (EchoAutomation.BypassException expected) {
                    Assert.areEqual('Missing Echo_Bypass_Validation', expected.getMessage());
                }
                EchoAction__mdt item = new EchoAction__mdt(Stage__c='AFTER',ActionType__c='FLOW');
                Assert.isTrue(EchoAutomation.isDisabled(item));
                System.runAs(new User(Id=originalId)) {
                    Assert.isFalse(EchoAutomation.isDisabled(item));
                }
            } finally { handle.close(); }
        }
    }
    @IsTest static void unauthorizedActions() { runCase('DENIED'); }

    private static EchoAction__mdt validationRule(String key,String expr,String gate) {
        return new EchoAction__mdt(DeveloperName=key,MasterLabel=key,ObjectName__c='Contact',
            Operation__c='INSERT',Stage__c='VALIDATION',ActionType__c='VALIDATION',
            ExecutionOrder__c=10,Active__c=true,Formula__c=expr,EntryCondition__c=gate,ErrorMessage__c=key);
    }
    private static void checkValidation(Id otherId,Set<Id> visible,String hiddenApi) {
        String expr='NOT(ISBLANK(ReportsTo.'+hiddenApi+'))';
        String gate='ReportsTo.LastName = "EchoParityOther"';
        EchoCache.clear();
        Set<Id> keys=visible.clone();
        keys.add(otherId);
        IEchoSelector q=EchoSelector.of('Contact').over('Id,LastName')
            .filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>keys});
        // Prime a user-mode negative entry for the inaccessible parent.
        Assert.areEqual(visible,new Map<Id,Contact>((List<Contact>)q.userMode().executeQuery()).keySet());
        for (Boolean reuse:new List<Boolean>{true,false}) {
            EchoCache.setEnabled(reuse);
            try {
                for (Boolean grouped:new List<Boolean>{false,true}) {
                    List<EchoAction__mdt> rules=new List<EchoAction__mdt>{
                        validationRule('GenericRejection',expr,grouped ? gate : null)
                    };
                    if (grouped) rules.add(validationRule('NeverReject','ReportsTo.LastName = "OtherValue"',null));
                    EchoEngine.routes=new Map<String,List<EchoAction__mdt>>{'Contact:INSERT:VALIDATION'=>rules};
                    Contact child=new Contact(LastName='Example',ReportsToId=otherId);
                    EchoEngine.dispatch('INSERT','VALIDATION',new List<Contact>{child},null);
                    Assert.isTrue(child.hasErrors(),'A registered rule must see the private parent and its hidden field');
                    Assert.areEqual('GenericRejection',child.getErrors()[0].getMessage());
                    Assert.isNull(child.getSObject('ReportsTo'));
                    Assert.areEqual(visible,new Map<Id,Contact>((List<Contact>)q.userMode().executeQuery()).keySet());
                }
            } finally { EchoCache.setEnabled(true); }
        }
        // Public formula helpers must not acquire the registered rule's authority.
        try {
            EchoFormula.plan('Contact','INSERT',gate).evaluateRows(
                new List<Contact>{new Contact(ReportsToId=otherId)},null);
            Assert.fail('Public formula helper read an inaccessible parent');
        } catch (EchoEngine.ConfigurationException expected) {
            Assert.isTrue(expected.getMessage().contains('inaccessible parent'));
        }
        try {
            EchoSelector.of('Contact').over('Id,'+hiddenApi).filter('Id IN :ids')
                .bindParams(new Map<String,Object>{'ids'=>keys}).userMode().executeQuery();
            Assert.fail('Validation leaked a restricted field into user mode');
        } catch (QueryException expected) { Assert.isNotNull(expected); }
    }
    @IsTest static void privateValidationParent() { runCase('VALIDATION'); }
}
