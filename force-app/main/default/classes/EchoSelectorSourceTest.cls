@IsTest
private class EchoSelectorSourceTest {
    private class FakeSource implements EchoSelectorSource {
        public List<SObject> fetchRows(String apiName, String projection, List<String> conditions,
                Map<String,Object> bindings, String sortField, Integer cap) {
            Assert.areEqual('Account',apiName);
            Assert.areEqual('Id, Name',projection);
            Assert.areEqual(new List<String>{'Name = :n'},conditions);
            Assert.areEqual('Demo',bindings.get('n'));
            Assert.areEqual('Name DESC',sortField);
            Assert.areEqual(1,cap);
            return new List<Account>{new Account(Name='Demo')};
        }
    }
    @IsTest static void injectForOneBuilder() {
        Integer beforeCount = Limits.getQueries();
        IEchoSelector request = EchoSelector.of('Account').over('Id, Name').usingSource(new FakeSource())
            .filter('Name = :n').bindParams(new Map<String,Object>{'n'=>'Demo'})
            .orderBy('Name DESC').setLimit(1);
        Assert.areEqual('SELECT Id, Name FROM Account WHERE Name = :n ORDER BY Name DESC LIMIT 1',request.toSOQL());
        Account result = (Account)request.executeQuery();
        Assert.areEqual('Demo',result.Name);
        Assert.areEqual(beforeCount,Limits.getQueries());
    }

    @IsTest static void modesRemainFluent() {
        IEchoSelector q=EchoSelector.of('Account').over('Id, Name').usingSource(new FakeSource())
            .filter('Name = :n').systemMode().bindParams(new Map<String,Object>{'n'=>'Demo'})
            .userMode().orderBy('Name DESC').setLimit(1).withoutCache().systemMode();
        Assert.areEqual('SELECT Id, Name FROM Account WHERE Name = :n ORDER BY Name DESC LIMIT 1',q.toSOQL());
        Assert.areEqual('Demo',((Account)q.refreshCache().userMode().executeQuery()).Name);
        Assert.areEqual(0,Limits.getQueries());
    }
}
