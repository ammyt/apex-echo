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
        q.executeQuery();
        Assert.areEqual(nativeMode ? 3 : 0,Limits.getQueries()-baseline);
        Assert.areEqual(1,EchoCache.stats().hits);
        q.userMode().executeQuery();
        Assert.areEqual(2,EchoCache.stats().hits);
        Assert.areEqual(nativeMode ? 3 : 0,Limits.getQueries()-baseline);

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
}
