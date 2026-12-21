@IsTest
private class EchoActionsTest {
    @IsTest static void changesStayOnTriggerRows() {
        Account a=new Account(Name='Keep',Phone='123');
        Account b=new Account(Name='Other');
        EchoBeforeSave.Request req=new EchoBeforeSave.Request();
        req.fields='Phone';
        req.records=new List<SObject>{new Account(Name='Ignore',Phone='456'),new Account(Phone='789')};
        List<EchoBeforeSave.Request> inputs=new List<EchoBeforeSave.Request>{req};
        try {
            EchoBeforeSave.run(inputs);
            Assert.fail('Accepted outside a registered Flow');
        } catch (EchoEngine.ConfigurationException ex) { Assert.isNotNull(ex); }
        try {
            EchoFlow.active=new EchoContext('INSERT','BEFORE',new List<SObject>{a,b},null);
            EchoBeforeSave.run(inputs);
            Assert.areEqual('Keep',a.Name);
            Assert.areEqual('456',a.Phone);
            Assert.areEqual('789',b.Phone);
            req.records.remove(1);
            try {
                EchoBeforeSave.run(inputs);
                Assert.fail('Accepted partial collection');
            } catch (EchoEngine.ConfigurationException ex) { Assert.isNotNull(ex); }
        } finally { EchoFlow.active=null; }
        Assert.areEqual(0,Limits.getDmlStatements());
    }
    private static EchoGetRecords.Request contacts(Account a) {
        EchoGetRecords.Request req=new EchoGetRecords.Request();
        req.records=new List<SObject>{a};
        req.sourceField='Id';
        req.targetObject='Contact';
        req.matchField='AccountId';
        req.fields='LastName';
        return req;
    }
    @IsTest static void relatedRecordsUseCurrentStore() {
        Echo db=Echo.start();
        try {
            Account a=new Account(Name='First'), b=new Account(Name='Second');
            db.insertRecords(new List<Account>{a,b});
            Contact c=new Contact(LastName='Old',AccountId=a.Id);
            EchoCreateRecords.Request addReq=new EchoCreateRecords.Request();
            addReq.records=new List<SObject>{c,new Contact(LastName='Other',AccountId=b.Id)};
            EchoCreateRecords.run(new List<EchoCreateRecords.Request>{addReq});
            EchoUpdateRecords.Request editReq=new EchoUpdateRecords.Request();
            editReq.records=new List<SObject>{new Contact(Id=c.Id,LastName='New')};
            EchoUpdateRecords.run(new List<EchoUpdateRecords.Request>{editReq});
            List<EchoGetRecords.Result> found=EchoGetRecords.run(
                new List<EchoGetRecords.Request>{contacts(a),contacts(b)});
            Assert.areEqual(1,found[0].matches.size());
            Assert.areEqual('New',found[0].matches[0].get('LastName'));
            Assert.areEqual('Other',found[1].matches[0].get('LastName'));
            EchoGetRecords.Request parentReq=new EchoGetRecords.Request();
            parentReq.records=found[0].matches;
            parentReq.sourceField='AccountId';
            parentReq.matchField='Id';
            parentReq.fields='Name';
            parentReq.targetObject='Account';
            parentReq.sorting='ASC';
            parentReq.maxRows=1;
            Assert.areEqual('First',EchoGetRecords.run(new List<EchoGetRecords.Request>{parentReq})[0].matches[0].get('Name'));
            EchoDeleteRecords.Request delReq=new EchoDeleteRecords.Request();
            delReq.records=found[0].matches;
            EchoDeleteRecords.run(new List<EchoDeleteRecords.Request>{delReq});
            Assert.areEqual(1,db.count(Contact.SObjectType));
            Assert.areEqual(0,EchoGetRecords.run(new List<EchoGetRecords.Request>{contacts(a)})[0].matches.size());
        } finally { db.stop(); }
    }
    @IsTest static void nativeGetAndFieldChoices() {
        Account a=new Account(Name='Native');
        insert a;
        insert new Contact(LastName='Contact',AccountId=a.Id);
        Integer startQueries=Limits.getQueries();
        List<EchoGetRecords.Result> result=EchoGetRecords.run(new List<EchoGetRecords.Request>{contacts(a),contacts(a)});
        Assert.areEqual(1,Limits.getQueries()-startQueries);
        Assert.areEqual('Contact',result[1].matches[0].get('LastName'));
        Assert.isTrue(EchoGetRecords.objectLabels().containsKey('Account'));
        Assert.isFalse(EchoGetRecords.fieldOptions('Contact').isEmpty());
    }
    @IsTest static void registeredFlowsRunInBulkAndReleaseContext() {
        Echo db=Echo.start();
        try {
            Account a=new Account(Name='First',Managed_Intake__c=true,AccountNumber='ac- 19');
            Account b=new Account(Name='Second',Managed_Intake__c=true,AccountNumber='ac- 20');
            db.insertRecords(new List<Account>{a,b});
            Assert.areEqual('AC-19',db.findById(a.Id).get('AccountNumber'));
            Assert.areEqual('AC-20',db.findById(b.Id).get('AccountNumber'));
            Assert.areEqual(4,db.count(Task.SObjectType));
            Assert.isNull(EchoFlow.active);
        } finally { db.stop(); }
    }
}
