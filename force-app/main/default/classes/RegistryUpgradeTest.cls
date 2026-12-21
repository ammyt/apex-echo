@IsTest
private class RegistryUpgradeTest {
    private static AutomationAction__mdt rule(String expr) {
        return new AutomationAction__mdt(DeveloperName='Upgrade_Example',MasterLabel='Upgrade Example',
            ObjectName__c='Account',Operation__c='UPDATE',Stage__c='VALIDATION',ActionType__c='VALIDATION',
            ExecutionOrder__c=15,Active__c=true,IncludePrior__c=false,Formula__c=expr,ErrorMessage__c='Account locked');
    }
    private static void registerRule(String expr) {
        AutomationEngine.routes = new Map<String,List<AutomationAction__mdt>>{
            'Account:UPDATE:VALIDATION'=>new List<AutomationAction__mdt>{rule(expr)}};
    }
    @IsTest static void priorValuesAndMemoryRollback() {
        registerRule('AND(ISCHANGED(Name), PRIORVALUE(Name) = "Protected", NOT(ISNEW()))');
        InMemoryDatabase db = InMemoryDatabase.start();
        try {
            Account a = new Account(Name='Protected');
            db.insertRecords(new List<Account>{a});
            db.updateRecords(new List<Account>{new Account(Id=a.Id,Phone='123')});
            try {
                db.updateRecords(new List<Account>{new Account(Id=a.Id,Name='Other')});
                Assert.fail('Renamed protected account');
            } catch (InMemoryDatabase.RejectedException ex) {
                Assert.isTrue(ex.getMessage().contains('Account locked'));
            }
            Assert.areEqual('Protected',db.findById(a.Id).get('Name'));
            Assert.areEqual('123',db.findById(a.Id).get('Phone'));
            Assert.isTrue(AutomationEngine.testRule('Account','AND(ISNEW(), NOT(ISCHANGED(Name)), Name = "ISNEW()")',new Account(Name='ISNEW()')));
        } finally { db.stop(); }
    }
    @IsTest static void globalsAndMetadata() {
        Assert.isTrue(AutomationEngine.testRule('Account',
            'AND(NOT(ISBLANK($User.Id)), NOT(ISBLANK($Profile.Name)))',new Account()));
        Assert.areEqual(FeatureManagement.checkPermission('Manage_Automation_Registry'),
            AutomationEngine.testRule('Account','$Permission.Manage_Automation_Registry',new Account()));
        Assert.areEqual(AutomationAction__mdt.getInstance('Clean_Number').Active__c,
            AutomationEngine.testRule('Account','$CustomMetadata.AutomationAction__mdt.Clean_Number.Active__c',new Account()));
    }
    @IsTest static void parentChainInMemory() {
        InMemoryDatabase db = InMemoryDatabase.start();
        try {
            Account root = new Account(Name='Root');
            db.insertRecords(new List<Account>{root});
            Account mid = new Account(Name='Mid',ParentId=root.Id);
            db.insertRecords(new List<Account>{mid});
            Account leaf = new Account(Name='Leaf',ParentId=mid.Id);
            db.insertRecords(new List<Account>{leaf});
            Contact c = new Contact(LastName='Test',AccountId=leaf.Id);
            Assert.isTrue(AutomationEngine.testRule('Contact','AND(Account.Name="Leaf",Account.Parent.Parent.Name="Root")',c));
            Assert.isNull(c.Account);
            Assert.isTrue(AutomationEngine.testRule('Contact','ISBLANK(Account.Name)',new Contact()));
            try {
                AutomationEngine.testRule('Contact','Account.Parent.Parent.Parent.Name="X"',c);
                Assert.fail('Fourth hop accepted');
            } catch (AutomationEngine.ConfigurationException ex) { Assert.isTrue(ex.getMessage().contains('three')); }
        } finally { db.stop(); }
    }
    @IsTest static void nativeBulkParentAndOldValue() {
        registerRule('AND(ISCHANGED(Name), Parent.Name="Protected")');
        Account parent = new Account(Name='Protected');
        insert parent;
        List<Account> batch = new List<Account>();
        for (Integer i=0;i<200;i++) batch.add(new Account(Name='Child '+i,ParentId=parent.Id));
        insert batch;
        for (Account a : batch) a.Name='Edited';
        Database.SaveResult[] results = Database.update(batch,false);
        Assert.areEqual(200,results.size());
        for (Integer i=0;i<results.size();i++) {
            Database.SaveResult sr = results[i];
            Assert.isFalse(sr.isSuccess(),'Unexpected successful update at row '+i);
            Database.Error err = sr.getErrors()[0];
            Assert.areEqual('Account locked',err.getMessage(),'Row '+i+' / '+err.getStatusCode());
            Assert.areEqual(StatusCode.FIELD_CUSTOM_VALIDATION_EXCEPTION,err.getStatusCode());
        }
    }

    @IsTest static void oneParentQueryPerBatch() {
        registerRule('AND(ISCHANGED(Name), Parent.Name="Protected")');
        Account lockedParent = new Account(Name='Protected');
        Account otherParent = new Account(Name='Other');
        insert new List<Account>{lockedParent,otherParent};
        List<Account> originals = new List<Account>();
        for (Integer i=0;i<200;i++) {
            originals.add(new Account(Name='Child '+i,
                ParentId=(i<100 ? lockedParent.Id : otherParent.Id)));
        }
        insert originals;
        Map<Id,SObject> prior = new Map<Id,SObject>();
        List<SObject> pending = new List<SObject>();
        for (Integer i=0;i<originals.size();i++) {
            Account original = originals[i];
            prior.put(original.Id,original);
            // 0..49 change under Protected, 50..99 stay unchanged,
            // 100..199 change under Other.
            pending.add(new Account(Id=original.Id,ParentId=original.ParentId,
                Name=(i>=50 && i<100 ? original.Name : 'Edited')));
        }
        // Measure the real selector outside the failed partial-save operation.
        Assert.isNull(DataStore.current().source(),'Expected native selector');
        Integer beforeQueries = Limits.getQueries();
        AutomationEngine.dispatch('UPDATE','VALIDATION',pending,prior);
        Integer used = Limits.getQueries()-beforeQueries;
        for (Integer i=0;i<pending.size();i++) {
            Assert.areEqual(i<50,pending[i].hasErrors(),'Unexpected result at row '+i);
            if (i<50) Assert.areEqual('Account locked',pending[i].getErrors()[0].getMessage());
        }
        Assert.areEqual(1,used,'Expected one parent query across 200 rows and two parent IDs');
    }
    @IsTest static void rejectInvalidSyntax() {
        for (String expr : new List<String>{'ISCHANGED(Parent.Name)','PRIORVALUE(Name) = Phone',
            'ISCHANGED(Unknown__c)','AND(ISCHANGED(Name),ISCHANGED(Phone),ISCHANGED(Fax),ISCHANGED(Website))'}) {
            try {
                AutomationEngine.validateAction(rule(expr));
                Assert.fail('Accepted '+expr);
            } catch (AutomationEngine.ConfigurationException ex) { Assert.isNotNull(ex.getMessage()); }
        }
    }
    @IsTest static void prepareMetadataOnly() {
        AutomationAction__mdt live = AutomationAction__mdt.getInstance('Clean_Number');
        AutomationAction__mdt draft = (AutomationAction__mdt)JSON.deserialize(JSON.serialize(live),AutomationAction__mdt.class);
        draft.ExecutionOrder__c = live.ExecutionOrder__c+1;
        List<AutomationAction__mdt> edits = new List<AutomationAction__mdt>{draft,rule('ISCHANGED(Name)')};
        List<Metadata.CustomMetadata> records = AutomationAdmin.prepare(edits,new List<AutomationAction__mdt>{live});
        Assert.areEqual(2,records.size());
        Assert.areEqual('AutomationAction.Clean_Number',records[0].fullName);
        Assert.areEqual(1,records[0].values.size());
        Assert.areEqual('ExecutionOrder__c',records[0].values[0].field);
        Assert.areEqual('AutomationAction.Upgrade_Example',records[1].fullName);
        try {
            AutomationAdmin.prepare(edits,new List<AutomationAction__mdt>{draft});
            Assert.fail('Accepted stale edit');
        } catch (AutomationEngine.ConfigurationException ex) { Assert.isTrue(ex.getMessage().contains('Reload')); }
    }
}