// Optional measurement. Deploy separately from the v3.6 runtime.
@IsTest
private class CacheLookupBenchmark {
    private static void runCase(Boolean memoryMode,Boolean caching,Boolean byParent) {
        Boolean previous=AutomationCache.isEnabled();
        InMemoryDatabase db;
        if(memoryMode) db=InMemoryDatabase.start();
        try {
            AutomationEngine.routes=new Map<String,List<AutomationAction__mdt>>();
            AutomationCache.setEnabled(caching);
            IDataStore provider=DataStore.current();
            List<Account> parents=new List<Account>();
            for(Integer i=0;i<20;i++) parents.add(new Account(Name='Office '+i));
            provider.insertRecords(parents);
            List<Contact> children=new List<Contact>();
            for(Integer i=0;i<200;i++){
                children.add(new Contact(LastName='Member '+i,AccountId=parents[Math.mod(i,20)].Id));
            }
            provider.insertRecords(children);
            Set<Id> ids=new Set<Id>();
            if(byParent) ids.add(parents[0].Id);
            else for(Integer i=0;i<10;i++) ids.add(children[i].Id);
            String predicateText=byParent?'AccountId IN :ids':'Id IN :ids';
            Map<String,Object> binds=new Map<String,Object>{'ids'=>ids};
            Integer seen=0;
            Test.startTest();
            if(memoryMode) db.resetReadStats();
            AutomationCache.clear();
            AutomationCache.resetStats();
            Integer q=Limits.getQueries(), h=Limits.getHeapSize(), cpu=Limits.getCpuTime();
            Long elapsed=Datetime.now().getTime();
            for(Integer i=0;i<10;i++){
                List<Contact> found=(List<Contact>)Selector.of('Contact').over('Id,LastName,AccountId')
                    .filter(predicateText).bindParams(binds).executeQuery();
                seen+=found.size();
            }
            elapsed=Datetime.now().getTime()-elapsed;
            cpu=Limits.getCpuTime()-cpu;
            h=Limits.getHeapSize()-h;
            q=Limits.getQueries()-q;
            AutomationCache.Stats stats=AutomationCache.stats();
            Test.stopTest();
            Assert.areEqual(100,seen);
            Assert.areEqual(memoryMode ? 0 : (caching ? 1 : 10),q);
            Assert.areEqual(caching ? 9 : 0,stats.hits);
            if(memoryMode){
                Assert.areEqual(byParent ? 1 : 0,db.indexBuilds);
                Assert.areEqual(byParent ? 220 : 0,db.scannedRows);
                Assert.areEqual(caching ? 10 : 100, db.returnedRows);
            }
            System.debug(LoggingLevel.ERROR,'LOOKUP36_RESULT '+JSON.serialize(new Map<String,Object>{
                'mode'=>memoryMode?'memory':'native','cache'=>caching?'on':'off',
                'path'=>byParent?'lookup':'id','cpu'=>cpu,'elapsed'=>elapsed,'heap'=>h,'queries'=>q,
                'hits'=>stats.hits,'indexBuilds'=>memoryMode?db.indexBuilds:null,
                'scannedRows'=>memoryMode?db.scannedRows:null,'returnedRows'=>memoryMode?db.returnedRows:null
            }));
        } finally {
            if(db!=null) db.stop();
            AutomationCache.setEnabled(previous);
        }
    }
    @IsTest static void memory_on_id(){runCase(true,true,false);}
    @IsTest static void memory_off_id(){runCase(true,false,false);}
    @IsTest static void memory_on_lookup(){runCase(true,true,true);}
    @IsTest static void memory_off_lookup(){runCase(true,false,true);}
    @IsTest static void native_on_id(){runCase(false,true,false);}
    @IsTest static void native_off_id(){runCase(false,false,false);}
    @IsTest static void native_on_lookup(){runCase(false,true,true);}
    @IsTest static void native_off_lookup(){runCase(false,false,true);}
}
