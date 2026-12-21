// Optional v3.5 diagnostic suite. Each method owns an isolated transaction.
@IsTest
private class AutomationCacheBenchmark {
    private class Sample {
        Integer cpu, heap, queries, queryRows, dml, dmlRows, fetches, hits;
        Long elapsed;
        Sample() {
            queries=Limits.getQueries();
            queryRows=Limits.getQueryRows();
            dml=Limits.getDmlStatements();
            dmlRows=Limits.getDmlRows();
            heap=Limits.getHeapSize();
            cpu=Limits.getCpuTime();
            elapsed=Datetime.now().getTime();
        }
        void finish() {
            elapsed=Datetime.now().getTime()-elapsed;
            cpu=Limits.getCpuTime()-cpu;
            heap=Limits.getHeapSize()-heap;
            queries=Limits.getQueries()-queries;
            queryRows=Limits.getQueryRows()-queryRows;
            dml=Limits.getDmlStatements()-dml;
            dmlRows=Limits.getDmlRows()-dmlRows;
            AutomationCache.Stats summary=AutomationCache.stats();
            fetches=summary.fetches;
            hits=summary.hits;
        }
    }
    private static void measure(Boolean memoryMode,Boolean caching,Integer rowCount,Integer ruleCount) {
        Boolean previous=AutomationCache.isEnabled();
        InMemoryDatabase db;
        if(memoryMode) db=InMemoryDatabase.start();
        try {
            AutomationEngine.routes=new Map<String,List<AutomationAction__mdt>>();
            AutomationCache.setEnabled(caching);
            IDataStore provider=DataStore.current();
            List<Account> parents=new List<Account>();
            for(Integer i=0;i<Math.min(10,rowCount);i++) {
                parents.add(new Account(Name='Office '+i,BillingCity='Berlin',Phone='12345'));
            }
            provider.insertRecords(parents);
            List<Account> children=new List<Account>();
            for(Integer i=0;i<rowCount;i++) {
                children.add(new Account(Name='Child '+i,ParentId=parents[Math.mod(i,parents.size())].Id));
            }
            provider.insertRecords(children);
            Set<Id> ids=new Set<Id>();
            List<Account> edits=new List<Account>();
            for(Account child:children) {
                ids.add(child.Id);
                edits.add(new Account(Id=child.Id,Name='Updated '+child.Name));
            }
            List<String> paths=new List<String>{'Parent.Name','Parent.BillingCity','Parent.Phone'};
            List<AutomationAction__mdt> rules=new List<AutomationAction__mdt>();
            for(Integer i=0;i<ruleCount;i++) {
                String labelValue='BenchRule'+i;
                rules.add(new AutomationAction__mdt(DeveloperName=labelValue,MasterLabel=labelValue,
                    ObjectName__c='Account',Operation__c='UPDATE',Stage__c='VALIDATION',
                    ActionType__c='VALIDATION',ExecutionOrder__c=i+1,Active__c=true,
                    Formula__c=paths[Math.mod(i,paths.size())]+' = "Blocked'+i+'"',
                    ErrorMessage__c=labelValue));
            }
            AutomationEngine.routes.put('Account:UPDATE:VALIDATION',rules);
            List<String> projections=new List<String>{'Id,Name','Name','Name,ParentId','ParentId','Id,Name,ParentId'};
            Integer seen=0;
            Integer traceStart=AutomationEngine.trace.size();
            Test.startTest();
            AutomationCache.clear();
            AutomationCache.resetStats();
            Sample reads=new Sample();
            for(String cols:projections) {
                List<Account> rows=(List<Account>)Selector.of('Account').over(cols)
                    .filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>ids}).executeQuery();
                seen+=rows.size();
            }
            reads.finish();
            AutomationCache.clear();
            AutomationCache.resetStats();
            Sample validation=new Sample();
            provider.updateRecords(edits);
            validation.finish();
            Test.stopTest();
            Assert.areEqual(rowCount*projections.size(),seen,'Unexpected selector result count');
            Assert.areEqual(ruleCount,AutomationEngine.trace.size()-traceStart,'Unexpected validation count');
            if(memoryMode) {
                db.assertNoDatabaseAccess();
                Assert.areEqual(edits[0].Name,db.findById(edits[0].Id).get('Name'));
            } else {
                Id firstId=edits[0].Id;
                Assert.areEqual(edits[0].Name,[SELECT Name FROM Account WHERE Id=:firstId].Name);
            }
            System.debug(LoggingLevel.ERROR,'CACHE35_RESULT '+JSON.serialize(new Map<String,Object>{
                'mode'=>memoryMode?'memory':'native','cache'=>caching,'rows'=>rowCount,'rules'=>ruleCount,
                'reads'=>reads,'validation'=>validation
            }));
        } finally {
            if(db!=null) db.stop();
            AutomationCache.setEnabled(previous);
        }
    }
    @IsTest static void memory_off_n1_r5() { measure(true,false,1,5); }
    @IsTest static void memory_on_n1_r5() { measure(true,true,1,5); }
    @IsTest static void native_off_n1_r5() { measure(false,false,1,5); }
    @IsTest static void native_on_n1_r5() { measure(false,true,1,5); }
    @IsTest static void memory_off_n1_r10() { measure(true,false,1,10); }
    @IsTest static void memory_on_n1_r10() { measure(true,true,1,10); }
    @IsTest static void native_off_n1_r10() { measure(false,false,1,10); }
    @IsTest static void native_on_n1_r10() { measure(false,true,1,10); }
    @IsTest static void memory_off_n1_r25() { measure(true,false,1,25); }
    @IsTest static void memory_on_n1_r25() { measure(true,true,1,25); }
    @IsTest static void native_off_n1_r25() { measure(false,false,1,25); }
    @IsTest static void native_on_n1_r25() { measure(false,true,1,25); }
    @IsTest static void memory_off_n50_r5() { measure(true,false,50,5); }
    @IsTest static void memory_on_n50_r5() { measure(true,true,50,5); }
    @IsTest static void native_off_n50_r5() { measure(false,false,50,5); }
    @IsTest static void native_on_n50_r5() { measure(false,true,50,5); }
    @IsTest static void memory_off_n50_r10() { measure(true,false,50,10); }
    @IsTest static void memory_on_n50_r10() { measure(true,true,50,10); }
    @IsTest static void native_off_n50_r10() { measure(false,false,50,10); }
    @IsTest static void native_on_n50_r10() { measure(false,true,50,10); }
    @IsTest static void memory_off_n50_r25() { measure(true,false,50,25); }
    @IsTest static void memory_on_n50_r25() { measure(true,true,50,25); }
    @IsTest static void native_off_n50_r25() { measure(false,false,50,25); }
    @IsTest static void native_on_n50_r25() { measure(false,true,50,25); }
    @IsTest static void memory_off_n200_r5() { measure(true,false,200,5); }
    @IsTest static void memory_on_n200_r5() { measure(true,true,200,5); }
    @IsTest static void native_off_n200_r5() { measure(false,false,200,5); }
    @IsTest static void native_on_n200_r5() { measure(false,true,200,5); }
    @IsTest static void memory_off_n200_r10() { measure(true,false,200,10); }
    @IsTest static void memory_on_n200_r10() { measure(true,true,200,10); }
    @IsTest static void native_off_n200_r10() { measure(false,false,200,10); }
    @IsTest static void native_on_n200_r10() { measure(false,true,200,10); }
    @IsTest static void memory_off_n200_r25() { measure(true,false,200,25); }
    @IsTest static void memory_on_n200_r25() { measure(true,true,200,25); }
    @IsTest static void native_off_n200_r25() { measure(false,false,200,25); }
    @IsTest static void native_on_n200_r25() { measure(false,true,200,25); }
}
