@IsTest
private class CacheIndexTest {
    private static ISelector byAccount(Set<Id> ids,String cols) {
        return Selector.of('Contact').over(cols).filter('AccountId IN :ids')
            .bindParams(new Map<String,Object>{'ids'=>ids});
    }
    private static List<Contact> contacts(Set<Id> ids) {
        return (List<Contact>)byAccount(ids,'Id,AccountId,LastName').executeQuery();
    }
    private static void collections(Boolean nativeMode) {
        IDataStore store=DataStore.current();
        Account a=new Account(Name='A'), b=new Account(Name='B'), c=new Account(Name='C');
        store.insertRecords(new List<Account>{a,b,c});
        Contact firstChild=new Contact(LastName='One',AccountId=a.Id);
        Contact secondChild=new Contact(LastName='Two',AccountId=b.Id);
        store.insertRecords(new List<Contact>{firstChild,secondChild});
        Set<Id> onlyA=new Set<Id>{a.Id}, onlyB=new Set<Id>{b.Id}, emptyParent=new Set<Id>{c.Id};
        AutomationCache.resetStats();
        Integer beforeCount=Limits.getQueries();
        List<Contact> first=contacts(new Set<Id>{a.Id,c.Id});
        Assert.areEqual(1,first.size());
        first[0].LastName='Unsaved';
        Assert.isTrue(contacts(emptyParent).isEmpty());
        List<Contact> both=contacts(new Set<Id>{a.Id,b.Id});
        Assert.areEqual(2,both.size());
        Assert.areEqual('One',contacts(onlyA)[0].LastName);
        Assert.areEqual(3,AutomationCache.stats().loadedIds);
        Assert.areEqual(2,AutomationCache.stats().relatedHits);
        Assert.areEqual(2,AutomationCache.stats().relatedFetches);
        Assert.areEqual(3,AutomationCache.stats().relatedKeys);
        Assert.areEqual(2,AutomationCache.stats().relatedRows);
        Assert.areEqual(nativeMode ? 2 : 0,Limits.getQueries()-beforeCount);
        List<Contact> narrower=(List<Contact>)byAccount(onlyA,'LastName').executeQuery();
        Assert.isFalse(narrower[0].getPopulatedFieldsAsMap().containsKey('AccountId'));
        narrower[0].LastName='Changed';
        Assert.areEqual('One',((List<Contact>)byAccount(onlyA,'LastName').executeQuery())[0].LastName);
        AutomationCache.invalidate(new Set<Id>{firstChild.Id});
        Assert.areEqual(0,AutomationCache.stats().relatedKeys);
        contacts(onlyA);
        store.updateRecords(new List<Contact>{new Contact(Id=firstChild.Id,AccountId=b.Id)});
        Assert.isTrue(contacts(onlyA).isEmpty());
        Assert.areEqual(2,contacts(onlyB).size());
        store.deleteRecords(new List<Contact>{secondChild});
        Assert.areEqual(1,contacts(onlyB).size());
        Assert.isTrue(contacts(emptyParent).isEmpty());
        store.insertRecords(new List<Contact>{new Contact(LastName='Added',AccountId=c.Id)});
        Assert.areEqual(1,contacts(emptyParent).size());
    }
    @IsTest static void nativeBuckets(){ collections(true); }
    @IsTest static void memoryBuckets(){
        InMemoryDatabase db=InMemoryDatabase.start();
        try { collections(false); } finally { db.stop(); }
    }
    @IsTest static void indexesAndProjection(){
        InMemoryDatabase db=InMemoryDatabase.start();
        try {
            Account a=new Account(Name='Parent'),b=new Account(Name='Other');
            db.insertRecords(new List<Account>{a,b});
            List<Contact> rows=new List<Contact>();
            for(Integer i=0;i<200;i++) rows.add(new Contact(LastName='Row '+i,AccountId=i<2?a.Id:b.Id));
            db.insertRecords(rows);
            db.resetReadStats();
            Set<Id> keys=new Set<Id>{rows[0].Id,rows[2].Id};
            Contact hit=(Contact)byAccount(new Set<Id>{a.Id},'LastName,Account.Name')
                .filter('Id IN :keys').bindParams(new Map<String,Object>{'keys'=>keys}).setLimit(1).executeQuery();
            Assert.areEqual('Row 0',hit.LastName);
            Assert.areEqual('Parent',hit.Account.Name);
            hit.LastName='Changed';
            hit.Account.Name='Also changed';
            Assert.areEqual('Parent',db.findById(a.Id).get('Name'));
            Assert.areEqual(0,db.scannedRows);
            Assert.areEqual(2,db.candidateRows);
            Assert.areEqual(1,db.returnedRows);
            Set<Id> parentIds=new Set<Id>{a.Id};
            List<Contact> first=(List<Contact>)byAccount(parentIds,'LastName').withoutCache().executeQuery();
            Assert.areEqual('Row 0',new Map<Id,Contact>(first).get(rows[0].Id).LastName);
            Assert.areEqual(1,db.indexBuilds);
            Assert.areEqual(202,db.scannedRows);
            List<Contact> subset=(List<Contact>)byAccount(parentIds,'LastName')
                .filter('LastName = :wanted').bindParams(new Map<String,Object>{'wanted'=>'Row 1'}).executeQuery();
            Assert.areEqual(1,subset.size());
            Assert.areEqual(1,db.indexBuilds);
            Assert.areEqual(202,db.scannedRows);
            Assert.areEqual(2,contacts(parentIds).size(),'A partial read must not populate a complete bucket');
            db.updateRecords(new List<Contact>{new Contact(Id=rows[0].Id,AccountId=b.Id)});
            Assert.areEqual(1,contacts(parentIds).size());
            Assert.areEqual(2,db.indexBuilds);
        } finally { db.stop(); }
    }
    @IsTest static void rollbackAfterFirstChunk(){
        InMemoryDatabase db=InMemoryDatabase.start();
        try {
            Account a=new Account(Name='Parent'),b=new Account(Name='Other');
            db.insertRecords(new List<Account>{a,b});
            List<Contact> rows=new List<Contact>();
            for(Integer i=0;i<200;i++) rows.add(new Contact(LastName='Row '+i,AccountId=a.Id));
            db.insertRecords(rows);
            Assert.areEqual(200,contacts(new Set<Id>{a.Id}).size());
            for(Contact row:rows) row.AccountId=b.Id;
            rows.add(rows[0]);
            try {
                db.updateRecords(rows);
                Assert.fail('Expected duplicate ID in second chunk');
            } catch(InMemoryDatabase.MemoryException e) {
                Assert.isTrue(e.getMessage().contains('duplicate ID'));
            }
            Assert.areEqual(0,AutomationCache.stats().relatedKeys);
            Assert.areEqual(200,contacts(new Set<Id>{a.Id}).size());
            Assert.isTrue(contacts(new Set<Id>{b.Id}).isEmpty());
            Assert.areEqual(2,db.indexBuilds);
        } finally { db.stop(); }
    }
    @IsTest static void isolatedFieldEnrichment(){
        List<Account> rows=new List<Account>{new Account(Name='One',Phone='123'),new Account(Name='Two',Phone='456')};
        insert rows;
        Set<Id> ids=new Set<Id>{rows[0].Id,rows[1].Id};
        AutomationCache.prefetch(Account.SObjectType,ids,new Set<String>{'Name'});
        AutomationCache.prefetch(Account.SObjectType,new Set<Id>{rows[0].Id},new Set<String>{'Phone'});
        Integer beforeCount=Limits.getQueries();
        ISelector q=Selector.of('Account').over('Name,Phone').filter('Id IN :ids')
            .bindParams(new Map<String,Object>{'ids'=>ids});
        List<Account> result=(List<Account>)q.executeQuery();
        Assert.areEqual(1,Limits.getQueries()-beforeCount,'Enrichment of one row must not mark the other complete');
        Assert.areEqual('456',new Map<Id,Account>(result).get(rows[1].Id).Phone);
        for(Account row:result) row.Phone='Overwritten';
        List<Account> again=(List<Account>)q.executeQuery();
        Assert.areEqual('123',new Map<Id,Account>(again).get(rows[0].Id).Phone);
        Assert.areEqual(1,Limits.getQueries()-beforeCount);
    }
    @IsTest static void nativeFlowSharesOnlyCompleteReads(){
        Account a=new Account(Name='Shared');
        insert a;
        insert new List<Contact>{new Contact(AccountId=a.Id,LastName='One'),new Contact(AccountId=a.Id,LastName='Two')};
        AutomationGetRecords.Request r=new AutomationGetRecords.Request();
        r.targetObject='Contact'; r.fields='LastName'; r.records=new List<SObject>{a};
        r.sourceField='Id'; r.matchField='AccountId';
        Set<Id> ids=new Set<Id>{a.Id};
        Integer startQueries=Limits.getQueries();
        List<Contact> limited=(List<Contact>)byAccount(ids,'LastName,AccountId').filter('LastName = :n')
            .bindParams(new Map<String,Object>{'n'=>'One'}).executeQuery();
        Assert.areEqual(1,limited.size());
        Assert.areEqual(2,contacts(ids).size());
        List<AutomationGetRecords.Result> output=AutomationGetRecords.run(new List<AutomationGetRecords.Request>{r});
        Assert.areEqual(2,output[0].matches.size());
        Assert.areEqual(2,Limits.getQueries()-startQueries);
        byAccount(ids,'LastName,AccountId').refreshCache().executeQuery();
        Assert.areEqual(3,Limits.getQueries()-startQueries);
        contacts(ids);
        Assert.areEqual(3,Limits.getQueries()-startQueries);
    }
}
