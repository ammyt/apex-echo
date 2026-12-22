@IsTest
private class EchoHealthTest {
    private static EchoAction__mdt rule(String label, Integer position) {
        return new EchoAction__mdt(DeveloperName=label,MasterLabel=label,
            ObjectName__c='Account',Operation__c='UPDATE',Stage__c='VALIDATION',
            ExecutionOrder__c=position,Active__c=true,ActionType__c='VALIDATION',
            Formula__c='Name = "Blocked"',ErrorMessage__c='Blocked');
    }
    @IsTest static void scopedOrderAndIsolation() {
        EchoAction__mdt other=rule('Other',10);
        other.Operation__c='INSERT';
        EchoAction__mdt inactive=rule('InactiveRule',10);
        inactive.Active__c=false;
        inactive.Formula__c='ISCHANGED(NoSuchEchoField363__c)';
        EchoAction__mdt missing=rule('BadClass',10);
        missing.ActionType__c='APEX';
        missing.Stage__c='BEFORE';
        missing.ApexClass__c='NoSuchEchoHandler363';
        EchoAction__mdt flowRow=rule('CheckFlow',10);
        flowRow.ActionType__c='FLOW';
        flowRow.Stage__c='AFTER';
        flowRow.FlowName__c='Review_Only';
        Integer beforeDml=Limits.getDmlStatements();
        EchoHealth.Report result=EchoHealth.inspect(new List<EchoAction__mdt>{
            rule('First',10),rule('Second',10),other,inactive,missing,flowRow
        });
        Assert.areEqual(6,result.checked);
        Assert.areEqual(3,result.warnings.size());
        Assert.areEqual(1,result.errors.size());
        Assert.isTrue(result.errors[0].contains('BadClass'));
        Assert.areEqual('Passed',result.findings[2].status);
        Assert.areEqual('Review',result.findings[5].status);
        Assert.areEqual(beforeDml,Limits.getDmlStatements());
        Assert.areEqual(0,EchoHealth.inspect(new List<EchoAction__mdt>()).checked);
    }
    @IsTest static void invalidRegistrationDetails() {
        EchoAction__mdt badObject=rule('MissingType',11);
        badObject.ObjectName__c='NoSuchEchoNamespace363__Unknown__c';
        EchoAction__mdt badField=rule('MissingField',12);
        badField.ErrorField__c='UnknownEcho363__c';
        EchoAction__mdt badExpr=rule('MissingParentField',13);
        badExpr.Formula__c='Parent.UnknownEcho363__c = "x"';
        EchoHealth.Report report=EchoHealth.inspect(new List<EchoAction__mdt>{badObject,badField,badExpr});
        Assert.areEqual(3,report.errors.size());
        Assert.isTrue(report.errors[1].contains('UnknownEcho363__c'));
        Assert.areEqual(EchoAction__mdt.getAll().size(),EchoHealth.check().checked);
    }
    @IsTest static void adminEndpointHonorsPermission() {
        Boolean allowed = FeatureManagement.checkPermission('Manage_Echo_Registry');
        try {
            String payload = EchoAdmin.registryHealth();
            Assert.isTrue(allowed);
            Map<String,Object> parsed = (Map<String,Object>)JSON.deserializeUntyped(payload);
            Assert.isTrue(parsed.containsKey('findings'));
        } catch (AuraHandledException ex) {
            Assert.isFalse(allowed);
        }
    }
    @IsTest static void qualifiedNamesDoNotAliasLocalFields() {
        Map<String,Schema.SObjectField> fields=Account.SObjectType.getDescribe().fields.getMap();
        Assert.areEqual(Account.Name,EchoDescribe.resolveField(fields,'Name'));
        Assert.isNull(EchoDescribe.resolveField(fields,'MissingPkg363__Name__c'));
    }
    @IsTest static void diagnosticsBeforeQuery() {
        Integer starting=Limits.getQueries();
        for (String path : new List<String>{'MissingEchoField363__c','Parent.Parent.Parent.Parent.Name','MissingLink.Name'}) {
            EchoGetRecords.Request r=new EchoGetRecords.Request();
            r.targetObject='Account';
            r.fields='Name';
            r.scopeMode='OBJECT';
            r.criteriaJson='{"logic":"AND","conditions":[{"field":"'+path+'","op":"eq","value":"x"}]}';
            try {
                EchoGetRecords.run(new List<EchoGetRecords.Request>{r});
                Assert.fail('Should reject '+path);
            } catch (EchoEngine.ConfigurationException ex) {
                Assert.isTrue(ex.getMessage().contains('[Account]'),ex.getMessage());
                Assert.isTrue(ex.getMessage().contains(path.substringBefore('.')),ex.getMessage());
            }
        }
        Assert.areEqual(starting,Limits.getQueries());
    }
    @IsTest static void allChangeCombinations() {
        EchoFormula plan=EchoFormula.plan('Account','UPDATE',
            'OR(AND(ISCHANGED(Name), NOT(ISCHANGED(Phone))), PRIORVALUE(BillingCity) = "Berlin")');
        Id key='001000000000001';
        for (Integer passIndex=0; passIndex<16; passIndex++) {
            Integer mask=Math.mod(passIndex,8);
            Boolean changedName=(mask & 1)!=0;
            Boolean changedPhone=(mask & 2)!=0;
            Boolean berlin=(mask & 4)!=0;
            Account oldRow=new Account(Id=key,Name='Acme',Phone='123',BillingCity=berlin ? 'Berlin' : 'Bonn');
            Account nextRow=new Account(Id=key,Name=changedName ? 'ACME' : 'Acme',Phone=changedPhone ? null : '123');
            Assert.areEqual((changedName && !changedPhone) || berlin,
                plan.evaluatePrepared(new List<SObject>{nextRow},new Map<Id,SObject>{key=>oldRow})[0]);
        }
    }
}
