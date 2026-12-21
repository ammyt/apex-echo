@IsTest
private class AutomationCacheTest {
    private static ISelector accounts(Set<Id> keys,String cols) {
        return Selector.of('Account').over(cols).filter('Id IN :keys')
            .bindParams(new Map<String,Object>{'keys'=>keys});
    }
    private static List<Account> read(Set<Id> keys,String cols) {
        return (List<Account>)accounts(keys,cols).executeQuery();
    }
    private static void scenarios(Boolean nativeMode) {
        Account a=new Account(Name='Alpha',BillingCity='Berlin');
        Account b=new Account(Name='Beta',BillingCity='Bonn');
        DataStore.current().insertRecords(new List<Account>{a,b});
        Set<Id> one=new Set<Id>{a.Id};
        Set<Id> both=new Set<Id>{a.Id,b.Id};
        AutomationCache.resetStats();
        Integer startQueries=Limits.getQueries();
        AutomationCache.prefetch(Account.SObjectType,one,new Set<String>{'Name','Phone'});
        Assert.areEqual(null,read(one,'Phone')[0].Phone);
        List<Account> result=read(both,'Id,Name');
        Assert.areEqual(2,result.size());
        Assert.areEqual(2,AutomationCache.stats().loadedIds,'Only fetch the second ID');
        result[0].Name='Unsaved edit';
        result[1].Name='Unsaved edit';
        Assert.areEqual('Alpha',read(one,'Name')[0].Name);
        List<Account> enriched=read(one,'Name,BillingCity');
        Assert.areEqual('Berlin',enriched[0].BillingCity);
        Assert.areEqual('Alpha',enriched[0].Name);
        List<Account> simple=read(one,'Name');
        Assert.isFalse(simple[0].getPopulatedFieldsAsMap().containsKey('BillingCity'));
        Assert.areEqual(3,AutomationCache.stats().fetches);
        Assert.areEqual(3,AutomationCache.stats().hits);
        Assert.areEqual(nativeMode?3:0,Limits.getQueries()-startQueries);
        List<Account> direct=(List<Account>)Selector.of('Account').over('Id, Name')
            .filter('Id = :key').bindParams(new Map<String,Object>{'key'=>a.Id}).executeQuery();
        Assert.areEqual('Alpha',direct[0].Name);
        Assert.areEqual(4,AutomationCache.stats().hits);

        accounts(one,'Name').withoutCache().executeQuery();
        Assert.areEqual(nativeMode?4:0,Limits.getQueries()-startQueries);
        accounts(one,'Name').refreshCache().executeQuery();
        Assert.areEqual(4,AutomationCache.stats().fetches);
        Assert.areEqual(nativeMode?5:0,Limits.getQueries()-startQueries);
        AutomationCache.invalidate(one);
        Assert.areEqual(1,AutomationCache.stats().cachedRecords);
        AutomationCache.invalidate(Account.SObjectType);
        Assert.areEqual(0,AutomationCache.stats().cachedRecords);

        read(one,'Name');
        DataStore.current().updateRecords(new List<Account>{new Account(Id=a.Id,Name='Changed')});
        Assert.areEqual('Changed',read(one,'Name')[0].Name);
        DataStore.current().deleteRecords(new List<Account>{a});
        Assert.isTrue(read(one,'Name').isEmpty());
        Integer countBefore=Limits.getQueries();
        Assert.isTrue(read(one,'Phone').isEmpty());
        Assert.areEqual(countBefore,Limits.getQueries());
        Assert.areEqual(1,AutomationCache.stats().negativeRecords);
    }
    @IsTest static void nativeCache() { scenarios(true); }
    @IsTest static void memoryCache() {
        InMemoryDatabase db=InMemoryDatabase.start();
        try { scenarios(false); } finally { db.stop(); }
    }
    @IsTest static void directWritesAndRollback() {
        Contact c=new Contact(LastName='Original');
        insert c;
        Set<Id> ids=new Set<Id>{c.Id};
        ISelector request=Selector.of('Contact').over('LastName').filter('Id IN :ids')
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
        InMemoryDatabase db=InMemoryDatabase.start();
        try {
            Assert.isTrue(read(ids,'Name').isEmpty());
            db.disableCaching();
            AutomationCache.resetStats();
            read(ids,'Name');
            read(ids,'Name');
            Assert.areEqual(2,AutomationCache.stats().bypasses);
        } finally { db.stop(); }
        Assert.isTrue(AutomationCache.isEnabled());
        Assert.areEqual('Real',read(ids,'Name')[0].Name);
    }
    private static AutomationAction__mdt rule(String key,String expr,String gate) {
        return new AutomationAction__mdt(DeveloperName=key,MasterLabel=key,ObjectName__c='Account',
            Operation__c='UPDATE',Stage__c='VALIDATION',ActionType__c='VALIDATION',
            ExecutionOrder__c=10,Active__c=true,IncludePrior__c=false,Formula__c=expr,
            EntryCondition__c=gate,ErrorMessage__c=key);
    }
    private static void registerRules(){
        AutomationEngine.routes=new Map<String,List<AutomationAction__mdt>>{
            'Account:UPDATE:VALIDATION'=>new List<AutomationAction__mdt>{
                rule('CheckName','Parent.Name = "Blocked"',null),
                rule('CheckCity','Parent.BillingCity = "Bonn"',null),
                rule('Gated','Parent.Phone = "123"','Name = "Never"')
            }};
    }
    @IsTest static void nativeParentsReadOnce(){
        Account parent=new Account(Name='Head office',BillingCity='Berlin');
        insert parent;
        List<Account> children=new List<Account>();
        for(Integer i=0;i<200;i++) children.add(new Account(Name='Child '+i,ParentId=parent.Id));
        insert children;
        registerRules();
        Integer startQueries=Limits.getQueries();
        update children;
        Assert.areEqual(1,Limits.getQueries()-startQueries,'Two unconditional rules share one read');
    }
    @IsTest static void rejectedMemoryWrite(){
        InMemoryDatabase db=InMemoryDatabase.start();
        try {
            Account parent=new Account(Name='Head office',BillingCity='Bonn');
            db.insertRecords(new List<Account>{parent});
            Account a=new Account(Name='Child',ParentId=parent.Id);
            db.insertRecords(new List<Account>{a});
            registerRules();
            Set<Id> ids=new Set<Id>{a.Id};
            read(ids,'Name');
            AutomationCache.resetStats();
            try {
                db.updateRecords(new List<Account>{new Account(Id=a.Id,Name='Changed')});
                Assert.fail('Expected rejection');
            } catch(InMemoryDatabase.RejectedException ex) {
                Assert.isTrue(ex.getMessage().contains('CheckCity'));
            }
            Assert.areEqual(1,AutomationCache.stats().fetches);
            Assert.areEqual(0,AutomationCache.stats().cachedRecords);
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
        AutomationGetRecords.Request r=new AutomationGetRecords.Request();
        r.targetObject='Account';
        r.records=new List<SObject>{child};
        r.sourceField='AccountId';
        r.matchField='Id';
        r.fields='Name';
        Integer beforeCount=Limits.getQueries();
        read(new Set<Id>{a.Id},'Name');
        List<AutomationGetRecords.Result> output=AutomationGetRecords.run(new List<AutomationGetRecords.Request>{r});
        Assert.areEqual('Shared',output[0].matches[0].get('Name'));
        Assert.areEqual(1,Limits.getQueries()-beforeCount);
    }
    @IsTest static void identicalIdsAcrossMemorySessions(){
        for(String labelValue:new List<String>{'First','Second'}){
            InMemoryDatabase db=InMemoryDatabase.start();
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
        AutomationCache.setEnabled(false);
        try {
            Integer startQueries=Limits.getQueries();
            update child;
            Assert.areEqual(2,Limits.getQueries()-startQueries);
        } finally { AutomationCache.setEnabled(true); }
    }
}
