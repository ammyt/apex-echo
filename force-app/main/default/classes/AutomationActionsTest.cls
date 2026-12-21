@IsTest
private class AutomationActionsTest {
    @IsTest static void changesStayOnTriggerRows() {
        Account a=new Account(Name='Keep',Phone='123');
        Account b=new Account(Name='Other');
        AutomationBeforeSave.Request req=new AutomationBeforeSave.Request();
        req.fields='Phone';
        req.records=new List<SObject>{new Account(Name='Ignore',Phone='456'),new Account(Phone='789')};
        List<AutomationBeforeSave.Request> inputs=new List<AutomationBeforeSave.Request>{req};
        try {
            AutomationBeforeSave.run(inputs);
            Assert.fail('Accepted outside a registered Flow');
        } catch (AutomationEngine.ConfigurationException ex) { Assert.isNotNull(ex); }
        try {
            AutomationFlow.active=new AutomationContext('INSERT','BEFORE',new List<SObject>{a,b},null);
            AutomationBeforeSave.run(inputs);
            Assert.areEqual('Keep',a.Name);
            Assert.areEqual('456',a.Phone);
            Assert.areEqual('789',b.Phone);
            req.records.remove(1);
            try {
                AutomationBeforeSave.run(inputs);
                Assert.fail('Accepted partial collection');
            } catch (AutomationEngine.ConfigurationException ex) { Assert.isNotNull(ex); }
        } finally { AutomationFlow.active=null; }
        Assert.areEqual(0,Limits.getDmlStatements());
    }
    private static AutomationGetRecords.Request contacts(Account a) {
        AutomationGetRecords.Request req=new AutomationGetRecords.Request();
        req.records=new List<SObject>{a};
        req.sourceField='Id';
        req.targetObject='Contact';
        req.matchField='AccountId';
        req.fields='LastName';
        return req;
    }
    @IsTest static void relatedRecordsUseCurrentStore() {
        InMemoryDatabase db=InMemoryDatabase.start();
        try {
            Account a=new Account(Name='First'), b=new Account(Name='Second');
            db.insertRecords(new List<Account>{a,b});
            Contact c=new Contact(LastName='Old',AccountId=a.Id);
            AutomationCreateRecords.Request addReq=new AutomationCreateRecords.Request();
            addReq.records=new List<SObject>{c,new Contact(LastName='Other',AccountId=b.Id)};
            AutomationCreateRecords.run(new List<AutomationCreateRecords.Request>{addReq});
            AutomationUpdateRecords.Request editReq=new AutomationUpdateRecords.Request();
            editReq.records=new List<SObject>{new Contact(Id=c.Id,LastName='New')};
            AutomationUpdateRecords.run(new List<AutomationUpdateRecords.Request>{editReq});
            List<AutomationGetRecords.Result> found=AutomationGetRecords.run(
                new List<AutomationGetRecords.Request>{contacts(a),contacts(b)});
            Assert.areEqual(1,found[0].matches.size());
            Assert.areEqual('New',found[0].matches[0].get('LastName'));
            Assert.areEqual('Other',found[1].matches[0].get('LastName'));
            AutomationGetRecords.Request parentReq=new AutomationGetRecords.Request();
            parentReq.records=found[0].matches;
            parentReq.sourceField='AccountId';
            parentReq.matchField='Id';
            parentReq.fields='Name';
            parentReq.targetObject='Account';
            parentReq.sorting='ASC';
            parentReq.maxRows=1;
            Assert.areEqual('First',AutomationGetRecords.run(new List<AutomationGetRecords.Request>{parentReq})[0].matches[0].get('Name'));
            AutomationDeleteRecords.Request delReq=new AutomationDeleteRecords.Request();
            delReq.records=found[0].matches;
            AutomationDeleteRecords.run(new List<AutomationDeleteRecords.Request>{delReq});
            Assert.areEqual(1,db.count(Contact.SObjectType));
            Assert.areEqual(0,AutomationGetRecords.run(new List<AutomationGetRecords.Request>{contacts(a)})[0].matches.size());
        } finally { db.stop(); }
    }
    @IsTest static void nativeGetAndFieldChoices() {
        Account a=new Account(Name='Native');
        insert a;
        insert new Contact(LastName='Contact',AccountId=a.Id);
        Integer startQueries=Limits.getQueries();
        List<AutomationGetRecords.Result> result=AutomationGetRecords.run(new List<AutomationGetRecords.Request>{contacts(a),contacts(a)});
        Assert.areEqual(1,Limits.getQueries()-startQueries);
        Assert.areEqual('Contact',result[1].matches[0].get('LastName'));
        Assert.isTrue(AutomationGetRecords.objectLabels().containsKey('Account'));
        Assert.isFalse(AutomationGetRecords.fieldOptions('Contact').isEmpty());
    }
    @IsTest static void registeredFlowsRunInBulkAndReleaseContext() {
        InMemoryDatabase db=InMemoryDatabase.start();
        try {
            Account a=new Account(Name='First',Managed_Intake__c=true,AccountNumber='ac- 19');
            Account b=new Account(Name='Second',Managed_Intake__c=true,AccountNumber='ac- 20');
            db.insertRecords(new List<Account>{a,b});
            Assert.areEqual('AC-19',db.findById(a.Id).get('AccountNumber'));
            Assert.areEqual('AC-20',db.findById(b.Id).get('AccountNumber'));
            Assert.areEqual(4,db.count(Task.SObjectType));
            Assert.isNull(AutomationFlow.active);
        } finally { db.stop(); }
    }
}
