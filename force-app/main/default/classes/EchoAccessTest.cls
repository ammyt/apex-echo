@IsTest
private class EchoAccessTest {
    private static EchoSelector selectorFor(Id key) {
        EchoSelector q=EchoSelector.of('Account').over('Id,Name');
        q.filter('Id = :key').bindParams(new Map<String,Object>{'key'=>key});
        return q;
    }
    private static void exercise(Boolean nativeMode) {
        Account a=new Account(Name='Echo first');
        EchoStore.systemMode().insertRecords(new List<Account>{a});
        EchoSelector q=selectorFor(a.Id);
        EchoCache.resetStats();
        Integer baseline=Limits.getQueries();
        q.executeQuery();
        q.userMode().executeQuery();
        Assert.areEqual(nativeMode ? 1 : 0,Limits.getQueries()-baseline);
        Assert.areEqual(1,EchoCache.stats().hits);
        List<Account> internalRows=(List<Account>)q.systemMode().executeQuery();
        Assert.areEqual('Echo first',internalRows[0].Name);
        internalRows[0].Name='Mutated';
        Assert.areEqual('Echo first',((List<Account>)q.executeQuery())[0].Name);
        Assert.areEqual(nativeMode ? 2 : 0,Limits.getQueries()-baseline);
        Assert.areEqual(1,EchoCache.stats().systemHits);
        Assert.areEqual(1,EchoCache.stats().systemFills);
        Assert.areEqual('Echo first',((List<Account>)q.userMode().executeQuery())[0].Name);
        Assert.areEqual(3,EchoCache.stats().hits);
        Assert.areEqual(nativeMode ? 2 : 0,Limits.getQueries()-baseline);

        EchoStore.systemMode().updateRecords(new List<Account>{new Account(Id=a.Id,Name='Echo changed')});
        Assert.areEqual(0,EchoCache.stats().cachedRecords);
        Assert.areEqual('Echo changed',((List<Account>)q.executeQuery())[0].Name);
        EchoStore.systemMode().deleteRecords(new List<Account>{a});
        Assert.isTrue(((List<Account>)q.executeQuery()).isEmpty());
        Assert.areEqual(1,EchoCache.stats().negativeRecords);
        Assert.isTrue(EchoStore.userMode()===EchoStore.current());
    }
    @IsTest static void nativeCacheAndInvalidation() { exercise(true); }
    @IsTest static void memoryRouting() {
        Echo db=Echo.start();
        try {
            Assert.isTrue(db===EchoStore.systemMode());
            exercise(false);
            db.assertNoDatabaseAccess();
        } finally { db.stop(); }
    }
    @IsTest static void failedWriteAndRelatedResults() {
        Account a=new Account(Name='Echo parent');
        EchoStore.userMode().insertRecords(new List<Account>{a});
        IEchoSelector related=EchoSelector.of('Contact').over('Id,LastName').filter('AccountId = :key')
            .bindParams(new Map<String,Object>{'key'=>a.Id});
        Assert.isTrue(((List<Contact>)related.executeQuery()).isEmpty());
        Assert.areEqual(1,EchoCache.stats().relatedKeys);
        EchoStore.systemMode().insertRecords(new List<Contact>{new Contact(AccountId=a.Id,LastName='Echo')});
        Assert.areEqual(0,EchoCache.stats().relatedKeys);
        Assert.areEqual(1,((List<Contact>)related.executeQuery()).size());
        selectorFor(a.Id).executeQuery();
        try {
            EchoStore.systemMode().insertRecords(new List<Account>{a});
            Assert.fail('An insert with an existing Id should fail');
        } catch (DmlException expected) {
            Assert.areEqual(0,EchoCache.stats().cachedRecords);
            Assert.areEqual(0,EchoCache.stats().relatedKeys);
        }
    }

    @IsTest static void coldSystemQueriesAndInvalidation() {
        Account a=new Account(Name='First');
        EchoStore.current().insertRecords(new List<Account>{a});
        EchoCache.resetStats();
        EchoSelector q=selectorFor(a.Id);
        Integer baseline=Limits.getQueries();
        q.systemMode().executeQuery();
        q.executeQuery();
        Assert.areEqual(2,Limits.getQueries()-baseline,'No user visibility yet');
        Assert.areEqual(2,EchoCache.stats().systemBypasses);
        q.userMode().executeQuery();
        q.systemMode().executeQuery();
        q.executeQuery();
        Assert.areEqual(4,Limits.getQueries()-baseline);
        Assert.areEqual(1,EchoCache.stats().systemHits);
        EchoCache.invalidate(new Set<Id>{a.Id});
        q.executeQuery();
        Assert.areEqual(5,Limits.getQueries()-baseline);
        q.userMode().executeQuery();
        q.systemMode().executeQuery();
        update as user new Account(Id=a.Id,Name='Direct change');
        Assert.areEqual('Direct change',((List<Account>)q.executeQuery())[0].Name);
        Assert.areEqual(0,EchoCache.stats().cachedRecords);
        EchoCache.setEnabled(false);
        try {
            q.userMode().executeQuery();
            q.systemMode().executeQuery();
            Assert.areEqual(1,EchoCache.stats().systemHits);
        } finally { EchoCache.setEnabled(true); }
    }

    @IsTest static void projectionAndLookupBoundaries() {
        Echo db=Echo.start();
        try {
            Account a=new Account(Name='A',Phone='123'), b=new Account(Name='B');
            db.insertRecords(new List<Account>{a,b});
            Set<Id> ids=new Set<Id>{a.Id,b.Id};
            EchoCache.resetStats();
            EchoCache.prefetch(Account.SObjectType,ids,new Set<String>{'Name'});
            IEchoSelector both=EchoSelector.of('Account').over('Id,Phone').systemMode()
                .filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>ids});
            Assert.areEqual(2,((List<Account>)both.executeQuery()).size());
            both.executeQuery();
            List<Account> limited=(List<Account>)selectorFor(a.Id).executeQuery();
            Assert.isFalse(limited[0].getPopulatedFieldsAsMap().containsKey('Phone'));
            List<Account> renamed=(List<Account>)selectorFor(a.Id).systemMode().executeQuery();
            Assert.areEqual('A',renamed[0].Name);
            Assert.isFalse(renamed[0].getPopulatedFieldsAsMap().containsKey('Phone'));
            Assert.areEqual(2,EchoCache.stats().systemFills);
            Assert.areEqual(1,EchoCache.stats().systemHits);
            EchoSelector.of('Contact').over('Id').systemMode().filter('AccountId IN :ids')
                .bindParams(new Map<String,Object>{'ids'=>ids}).executeQuery();
            Assert.areEqual(1,EchoCache.stats().systemBypasses);
            both.refreshCache().executeQuery();
            Assert.areEqual(0,EchoCache.stats().cachedRecords);
            db.assertNoDatabaseAccess();
        } finally { db.stop(); }
    }

    private static Map<Id,Account> systemRows(Set<Id> ids,String fields) {
        List<Account> rows=(List<Account>)EchoSelector.of('Account').over(fields).systemMode()
            .filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>ids}).executeQuery();
        return new Map<Id,Account>(rows);
    }
    private static void enrichment(Boolean nativeMode) {
        Account a=new Account(Name='Echo A',Phone='123',BillingCity='Berlin');
        Account b=new Account(Name='Echo B',BillingCity='Hamburg');
        EchoStore.current().insertRecords(new List<Account>{a,b});
        Set<Id> pair=new Set<Id>{a.Id,b.Id};
        Set<Id> one=new Set<Id>{a.Id};
        EchoCache.prefetch(Account.SObjectType,pair,new Set<String>{'Name'});
        EchoCache.resetStats();
        Integer baseline=Limits.getQueries();
        systemRows(pair,'Id,Name');
        Account first=systemRows(one,'Name, Phone').get(a.Id);
        Assert.areEqual('123',first.Phone);
        first.Phone='Caller edit';
        Assert.areEqual(2,EchoCache.stats().systemColumnsFetched,'Name once, then Phone only');
        Map<Id,Account> both=systemRows(pair,'Phone,Name,Id');
        Assert.areEqual('123',both.get(a.Id).Phone);
        Assert.isNull(both.get(b.Id).Phone);
        Assert.areEqual(4,EchoCache.stats().loadedIds,'2 initial, 1 for A, 1 for B');
        Assert.areEqual(3,EchoCache.stats().systemColumnsFetched);
        Account narrow=systemRows(pair,'name, Id').get(a.Id);
        Assert.areEqual('Echo A',narrow.Name);
        Assert.isFalse(narrow.getPopulatedFieldsAsMap().containsKey('Phone'));
        Assert.isNull(systemRows(pair,'Id,Phone').get(b.Id).Phone);
        Assert.areEqual(2,EchoCache.stats().systemHits,'Null is loaded too');
        Assert.areEqual('Berlin',systemRows(pair,'Id,Phone,BillingCity,Name').get(a.Id).BillingCity);
        Assert.areEqual(4,EchoCache.stats().systemColumnsFetched);
        Assert.areEqual('123',systemRows(one,'Phone').get(a.Id).Phone);
        Assert.areEqual(nativeMode ? 4 : 0,Limits.getQueries()-baseline);
        Account userRow=((List<Account>)selectorFor(a.Id).executeQuery())[0];
        Assert.isFalse(userRow.getPopulatedFieldsAsMap().containsKey('Phone'));
        EchoStore.systemMode().updateRecords(new List<Account>{new Account(Id=a.Id,Phone='456')});
        Assert.areEqual('456',systemRows(one,'Phone').get(a.Id).Phone);
        Assert.areEqual(1,EchoCache.stats().systemBypasses);
    }
    @IsTest static void nativeEnrichment() { enrichment(true); }
    @IsTest static void memoryEnrichment() {
        Echo db=Echo.start();
        try { enrichment(false); } finally { db.stop(); }
    }
    @IsTest static void differentColumnsInSameBatch() {
        Echo db=Echo.start();
        try {
            Account a=new Account(Name='A',Phone='111'),b=new Account(Name='B',Phone='222');
            db.insertRecords(new List<Account>{a,b});
            Set<Id> pair=new Set<Id>{a.Id,b.Id};
            EchoCache.prefetch(Account.SObjectType,pair,new Set<String>{'Name'});
            systemRows(new Set<Id>{a.Id},'Name');
            systemRows(new Set<Id>{b.Id},'Phone');
            EchoCache.resetStats();
            Map<Id,Account> rows=systemRows(pair,'Name,Phone');
            Assert.areEqual('111',rows.get(a.Id).Phone);
            Assert.areEqual('B',rows.get(b.Id).Name);
            Assert.areEqual(1,EchoCache.stats().systemFills);
            Assert.areEqual(2,EchoCache.stats().systemColumnsFetched);
            Assert.areEqual('222',systemRows(pair,'Id,Phone,Name').get(b.Id).Phone);
            Assert.areEqual(1,EchoCache.stats().systemHits);
        } finally { db.stop(); }
    }
}
