@IsTest
private class EchoCacheTest {
    private static IEchoSelector accounts(Set<Id> keys,String cols) {
        return EchoSelector.of('Account').over(cols).filter('Id IN :keys')
            .bindParams(new Map<String,Object>{'keys'=>keys});
    }
    private static List<Account> read(Set<Id> keys,String cols) {
        return (List<Account>)accounts(keys,cols).executeQuery();
    }
    private static void scenarios(Boolean nativeMode) {
        Account a=new Account(Name='Alpha',BillingCity='Berlin');
        Account b=new Account(Name='Beta',BillingCity='Bonn');
        EchoStore.current().insertRecords(new List<Account>{a,b});
        Set<Id> one=new Set<Id>{a.Id};
        Set<Id> both=new Set<Id>{a.Id,b.Id};
        EchoCache.resetStats();
        Integer startQueries=Limits.getQueries();
        EchoCache.prefetch(Account.SObjectType,one,new Set<String>{'Name','Phone'});
        Assert.areEqual(null,read(one,'Phone')[0].Phone);
        List<Account> result=read(both,'Id,Name');
        Assert.areEqual(2,result.size());
        Assert.areEqual(2,EchoCache.stats().loadedIds,'Only fetch the second ID');
        result[0].Name='Unsaved edit';
        result[1].Name='Unsaved edit';
        Assert.areEqual('Alpha',read(one,'Name')[0].Name);
        List<Account> enriched=read(one,'Name,BillingCity');
        Assert.areEqual('Berlin',enriched[0].BillingCity);
        Assert.areEqual('Alpha',enriched[0].Name);
        List<Account> simple=read(one,'Name');
        Assert.isFalse(simple[0].getPopulatedFieldsAsMap().containsKey('BillingCity'));
        Assert.areEqual(3,EchoCache.stats().fetches);
        Assert.areEqual(3,EchoCache.stats().hits);
        Assert.areEqual(nativeMode?3:0,Limits.getQueries()-startQueries);
        List<Account> direct=(List<Account>)EchoSelector.of('Account').over('Id, Name')
            .filter('Id = :key').bindParams(new Map<String,Object>{'key'=>a.Id}).executeQuery();
        Assert.areEqual('Alpha',direct[0].Name);
        Assert.areEqual(4,EchoCache.stats().hits);

        accounts(one,'Name').withoutCache().executeQuery();
        Assert.areEqual(nativeMode?4:0,Limits.getQueries()-startQueries);
        accounts(one,'Name').refreshCache().executeQuery();
        Assert.areEqual(4,EchoCache.stats().fetches);
        Assert.areEqual(nativeMode?5:0,Limits.getQueries()-startQueries);
        EchoCache.invalidate(one);
        Assert.areEqual(1,EchoCache.stats().cachedRecords);
        EchoCache.invalidate(Account.SObjectType);
        Assert.areEqual(0,EchoCache.stats().cachedRecords);

        read(one,'Name');
        EchoStore.current().updateRecords(new List<Account>{new Account(Id=a.Id,Name='Changed')});
        Assert.areEqual('Changed',read(one,'Name')[0].Name);
        EchoStore.current().deleteRecords(new List<Account>{a});
        Assert.isTrue(read(one,'Name').isEmpty());
        Integer countBefore=Limits.getQueries();
        Assert.isTrue(read(one,'Phone').isEmpty());
        Assert.areEqual(countBefore,Limits.getQueries());
        Assert.areEqual(1,EchoCache.stats().negativeRecords);
    }
    @IsTest static void nativeCache() { scenarios(true); }
    @IsTest static void memoryCache() {
        Echo db=Echo.start();
        try { scenarios(false); } finally { db.stop(); }
    }
    @IsTest static void directWritesAndRollback() {
        Contact c=new Contact(LastName='Original');
        insert c;
        Set<Id> ids=new Set<Id>{c.Id};
        IEchoSelector request=EchoSelector.of('Contact').over('LastName').filter('Id IN :ids')
            .bindParams(new Map<String,Object>{'ids'=>ids});
        Savepoint checkpoint=Database.setSavepoint();
        Assert.areEqual('Original',((List<Contact>)request.executeQuery())[0].LastName);
        c.LastName='Changed';
        update c;
        Assert.areEqual('Changed',((List<Contact>)request.executeQuery())[0].LastName);
        Database.rollback(checkpoint);
        Assert.areEqual('Original',((List<Contact>)request.executeQuery())[0].LastName);
    }
    @IsTest static void providersAndSwitches() {
        Account nativeAccount=new Account(Name='Real');
        insert nativeAccount;
        Set<Id> ids=new Set<Id>{nativeAccount.Id};
        Assert.areEqual('Real',read(ids,'Name')[0].Name);
        Echo db=Echo.start();
        try {
            Assert.isTrue(read(ids,'Name').isEmpty());
            db.disableCaching();
            EchoCache.resetStats();
            read(ids,'Name');
            read(ids,'Name');
            Assert.areEqual(2,EchoCache.stats().bypasses);
        } finally { db.stop(); }
        Assert.isTrue(EchoCache.isEnabled());
        Assert.areEqual('Real',read(ids,'Name')[0].Name);
    }
    private static EchoAction__mdt rule(String key,String expr,String gate) {
        return new EchoAction__mdt(DeveloperName=key,MasterLabel=key,ObjectName__c='Account',
            Operation__c='UPDATE',Stage__c='VALIDATION',ActionType__c='VALIDATION',
            ExecutionOrder__c=10,Active__c=true,IncludePrior__c=false,Formula__c=expr,
            EntryCondition__c=gate,ErrorMessage__c=key);
    }
    private static void registerRules(){
        EchoEngine.routes=new Map<String,List<EchoAction__mdt>>{
            'Account:UPDATE:VALIDATION'=>new List<EchoAction__mdt>{
                rule('CheckName','Parent.Name = "Blocked"',null),
                rule('CheckCity','Parent.BillingCity = "Bonn"',null),
                rule('Gated','Parent.Phone = "123"','Name = "Never"')
            }};
    }
    @IsTest static void dispatchParentsReadOnce(){
        Account parent=new Account(Name='Head office',BillingCity='Berlin');
        insert parent;
        List<Account> children=new List<Account>();
        for(Integer i=0;i<200;i++) children.add(new Account(Name='Child '+i,ParentId=parent.Id));
        insert children;
        registerRules();
        Integer startQueries=Limits.getQueries();
        // Exercise real parent queries without requiring an Account trigger.
        EchoEngine.dispatch('UPDATE','VALIDATION',children,null);
        Assert.areEqual(1,Limits.getQueries()-startQueries,'Two unconditional rules share one read');
    }
    @IsTest static void rejectedMemoryWrite(){
        Echo db=Echo.start();
        try {
            Account parent=new Account(Name='Head office',BillingCity='Bonn');
            db.insertRecords(new List<Account>{parent});
            Account a=new Account(Name='Child',ParentId=parent.Id);
            db.insertRecords(new List<Account>{a});
            registerRules();
            Set<Id> ids=new Set<Id>{a.Id};
            read(ids,'Name');
            EchoCache.resetStats();
            try {
                db.updateRecords(new List<Account>{new Account(Id=a.Id,Name='Changed')});
                Assert.fail('Expected rejection');
            } catch(Echo.RejectedException ex) {
                Assert.isTrue(ex.getMessage().contains('CheckCity'));
            }
            Assert.areEqual(1,EchoCache.stats().fetches);
            Assert.areEqual(0,EchoCache.stats().cachedRecords);
            Assert.areEqual('Child',read(ids,'Name')[0].Name);
        } finally { db.stop(); }
    }
    @IsTest static void incompleteQueriesBypass(){
        Account a=new Account(Name='First');
        insert a;
        Set<Id> ids=new Set<Id>{a.Id};
        read(ids,'Name');
        Integer startQueries=Limits.getQueries();
        List<Account> noRows=(List<Account>)accounts(ids,'Name').filter('Name = :wanted')
            .bindParams(new Map<String,Object>{'wanted'=>'Different'}).executeQuery();
        Assert.isTrue(noRows.isEmpty());
        Account single=(Account)accounts(ids,'Name').setLimit(1).executeQuery();
        Assert.areEqual(a.Id,single.Id);
        accounts(ids,'Name').orderBy('Name DESC').executeQuery();
        Assert.areEqual(3,Limits.getQueries()-startQueries);
    }
    @IsTest static void apexAndFlowShareIdReads(){
        Account a=new Account(Name='Shared');
        insert a;
        Contact child=new Contact(AccountId=a.Id,LastName='Example');
        EchoGetRecords.Request r=new EchoGetRecords.Request();
        r.targetObject='Account';
        r.records=new List<SObject>{child};
        r.sourceField='AccountId';
        r.matchField='Id';
        r.fields='Name';
        Integer beforeCount=Limits.getQueries();
        read(new Set<Id>{a.Id},'Name');
        List<EchoGetRecords.Result> output=EchoGetRecords.run(new List<EchoGetRecords.Request>{r});
        Assert.areEqual('Shared',output[0].matches[0].get('Name'));
        Assert.areEqual(1,Limits.getQueries()-beforeCount);
    }
    @IsTest static void identicalIdsAcrossMemorySessions(){
        for(String labelValue:new List<String>{'First','Second'}){
            Echo db=Echo.start();
            try {
                Account a=new Account(Name=labelValue);
                db.insertRecords(new List<Account>{a});
                Assert.areEqual(labelValue,read(new Set<Id>{a.Id},'Name')[0].Name);
            } finally { db.stop(); }
        }
    }
    @IsTest static void uncachedParentBaseline(){
        Account parent=new Account(Name='Parent',BillingCity='Berlin');
        insert parent;
        Account child=new Account(Name='Child',ParentId=parent.Id);
        insert child;
        registerRules();
        EchoCache.setEnabled(false);
        try {
            Integer startQueries=Limits.getQueries();
            EchoEngine.dispatch('UPDATE','VALIDATION',new List<SObject>{child},null);
            Assert.areEqual(2,Limits.getQueries()-startQueries);
        } finally { EchoCache.setEnabled(true); }
    }

    @IsTest static void validationReadsAreLocal() {
        Account rootRow=new Account(Name='EchoRoot');
        insert rootRow;
        Account parent=new Account(Name='EchoParent',ParentId=rootRow.Id);
        insert parent;
        EchoEngine.routes=new Map<String,List<EchoAction__mdt>>{
            'Account:UPDATE:VALIDATION'=>new List<EchoAction__mdt>{
                rule('NestedA','Parent.Parent.Name = "EchoRoot"','Name = "Check"'),
                rule('NestedB','Parent.Parent.Name = "Other"','Name = "Check"')
            }};
        EchoCache.clear();
        for (Boolean reuse:new List<Boolean>{true,false}) {
            EchoCache.setEnabled(reuse);
            try {
                Account child=new Account(Name='Check',ParentId=parent.Id);
                Account skipped=new Account(Name='Skip',ParentId=parent.Id);
                Integer beforeCount=Limits.getQueries();
                EchoEngine.dispatch('UPDATE','VALIDATION',new List<Account>{child,skipped},null);
                Assert.areEqual(reuse ? 2 : 4,Limits.getQueries()-beforeCount);
                Assert.areEqual('NestedA',child.getErrors()[0].getMessage());
                Assert.isFalse(skipped.hasErrors());
                Assert.isNull(child.getSObject('Parent'));
                Assert.areEqual(0,EchoCache.stats().cachedRecords);
            } finally { EchoCache.setEnabled(true); }
        }
        // A subsequent dispatch must read the new state, even in this transaction.
        rootRow.Name='Changed';
        update rootRow;
        Account again=new Account(Name='Check',ParentId=parent.Id);
        EchoEngine.dispatch('UPDATE','VALIDATION',new List<Account>{again},null);
        Assert.isFalse(again.hasErrors());
    }
}
