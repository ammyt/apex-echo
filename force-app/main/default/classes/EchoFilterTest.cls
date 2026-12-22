@IsTest
private class EchoFilterTest {
    private static EchoGetRecords.Request baseRequest() {
        EchoGetRecords.Request r=new EchoGetRecords.Request();
        r.scopeMode='OBJECT';
        r.targetObject='Account';
        r.fields='Name';
        return r;
    }
    private static List<SObject> fetch(EchoGetRecords.Request r) {
        return EchoGetRecords.run(new List<EchoGetRecords.Request>{r})[0].matches;
    }
    private static void scenarios() {
        Account parent=new Account(Name='Source');
        EchoStore.current().insertRecords(new List<Account>{parent});
        List<Account> rows=new List<Account>{
            new Account(Name='Sample Alpha',AnnualRevenue=500,ParentId=parent.Id,BillingCity='Berlin'),
            new Account(Name='Sample Beta',AnnualRevenue=700,ParentId=parent.Id,BillingCity='Bonn'),
            new Account(Name='Sample Gamma',AnnualRevenue=800,BillingCity='Berlin'),
            new Account(Name='Literal 50%_off',AnnualRevenue=1500),
            new Account(Name='Literal 500Xoff',AnnualRevenue=1400)
        };
        EchoStore.current().insertRecords(rows);
        EchoGetRecords.Request r=baseRequest();
        r.criteriaJson='{"logic":"1 AND (2 OR 3)","conditions":['+
            '{"field":"Name","op":"starts","value":"Sample "},'+
            '{"field":"BillingCity","op":"eq","slot":1},'+
            '{"field":"AnnualRevenue","op":"ge","value":"700"}]}';
        r.input1='Berlin';
        r.sorting='DESC'; r.sortBy='AnnualRevenue'; r.maxRows=2;
        Integer initialQueries=Limits.getQueries();
        List<SObject> resultRows=fetch(r);
        Assert.areEqual(EchoStore.current().source()==null ? 1 : 0,Limits.getQueries()-initialQueries);
        Assert.areEqual(2,resultRows.size());
        Assert.areEqual('Sample Gamma',resultRows[0].get('Name'));
        Assert.areEqual('Sample Beta',resultRows[1].get('Name'));
        Assert.isFalse(resultRows[0].getPopulatedFieldsAsMap().containsKey('AnnualRevenue'));
        r.maxRows=1; r.sorting='ASC';
        Assert.areEqual('Sample Alpha',fetch(r)[0].get('Name'));
        r.maxRows=null; r.sortBy=null; r.sorting=null;
        r.criteriaJson='{"logic":"AND","conditions":[{"field":"Name","op":"contains","value":"50%_"}]}';
        Assert.areEqual(1,fetch(r).size());
        r.criteriaJson='{"logic":"AND","conditions":[{"field":"Name","op":"ends","value":"Gamma"},{"field":"ParentId","op":"blank"}]}';
        Assert.areEqual(1,fetch(r).size());
        r.scopeMode='RELATED'; r.matchField='ParentId'; r.sourceField='Id';
        r.records=new List<SObject>{parent};
        r.criteriaJson='{"logic":"OR","conditions":[{"field":"BillingCity","op":"eq","value":"Bonn"},{"field":"BillingCity","op":"eq","value":"Berlin"}]}';
        Assert.areEqual(2,fetch(r).size(),'Never include Gamma from another parent');
        r.records.clear();
        Assert.areEqual(0,fetch(r).size(),'Empty relationship scope must stay empty');
        r.records.add(parent);
        r.criteriaJson=null; r.scopeMode=null; r.sorting='DESC';
        Assert.areEqual('Sample Beta',fetch(r)[0].get('Name'),'Legacy Name ordering');
    }
    @IsTest static void memoryFilters() {
        Echo db=Echo.start();
        try { scenarios(); } finally { db.stop(); }
    }
    @IsTest static void nativeFilters() { scenarios(); }
    private static void mustReject(EchoGetRecords.Request r) {
        Integer countBefore=Limits.getQueries();
        try {
            fetch(r);
            Assert.fail('Unsafe input was accepted');
        } catch (EchoEngine.ConfigurationException ex) {
            Assert.isNotNull(ex.getMessage());
        }
        Assert.areEqual(countBefore,Limits.getQueries());
    }
    @IsTest static void invalidInputsFailBeforeQuery() {
        EchoGetRecords.Request r=baseRequest();
        r.sorting='DESC'; r.sortBy='Name LIMIT 1';
        mustReject(r);
        r.sortBy='Name';
        r.criteriaJson='{"logic":"1 OR 2","conditions":[{"field":"Name","op":"eq","value":"Demo"}]}';
        mustReject(r);
        r.criteriaJson='{"logic":"AND","conditions":[{"field":"Name","op":"gt","value":"X"}]}';
        mustReject(r);
        r.criteriaJson='{"logic":"OR","conditions":[{"field":"Name FROM Account","op":"eq","value":"X"}]}';
        mustReject(r);
        r.criteriaJson='{"logic":"AND","conditions":[{"field":"Name","op":"eq","slot":1}]}';
        mustReject(r);
    }
    @IsTest static void typedFilters() {
        EchoRecordFilter plan=new EchoRecordFilter(
            User.SObjectType.getDescribe().fields.getMap(),
            '{"logic":"AND","conditions":[{"field":"CreatedDate","op":"ge","value":"2024-01-01 00:00:00"},'+
            '{"field":"IsActive","op":"eq","value":"false"}]}',
            new List<String>(),null,null);
        Assert.isTrue(plan.binds.get('flt0') instanceof Datetime);
        Assert.areEqual(false,plan.binds.get('flt1'));
    }
    private static EchoGetRecords.Request cityRequest(String city) {
        EchoGetRecords.Request r=baseRequest();
        r.criteriaJson='{"logic":"AND","conditions":[{"field":"BillingCity","op":"eq","slot":1}]}';
        r.input1=city;
        r.sortBy='AnnualRevenue';
        r.sorting='DESC';
        return r;
    }
    private static void advancedScenarios(){
        Account hq=new Account(Name='HQ',BillingCity='Paris');
        EchoStore.current().insertRecords(new List<Account>{hq});
        Account east=new Account(Name='East',ParentId=hq.Id,BillingCity='Berlin',AnnualRevenue=100);
        Account west=new Account(Name='West',BillingCity='Bonn',AnnualRevenue=300);
        EchoStore.current().insertRecords(new List<Account>{east,west});
        Account shop=new Account(Name='Shop',ParentId=east.Id,BillingCity='Berlin',AnnualRevenue=200);
        EchoStore.current().insertRecords(new List<Account>{shop});
        EchoGetRecords.Request berlin=cityRequest('Berlin');
        berlin.maxRows=1;
        List<EchoGetRecords.Request> requests=new List<EchoGetRecords.Request>{
            berlin,cityRequest('Bonn'),cityRequest('Vienna'),cityRequest('Berlin')
        };
        Integer queryStart=Limits.getQueries();
        List<EchoGetRecords.Result> answers=EchoGetRecords.run(requests);
        Assert.areEqual(EchoStore.current().source()==null?1:0,Limits.getQueries()-queryStart);
        Assert.areEqual(4,answers.size());
        Assert.areEqual(1,answers[0].matches.size());
        Assert.areEqual(shop.Id,answers[0].matches[0].Id);
        Assert.areEqual(west.Id,answers[1].matches[0].Id);
        Assert.areEqual(0,answers[2].matches.size());
        Assert.areEqual(2,answers[3].matches.size());
        Assert.isFalse(answers[3].matches[0].getPopulatedFieldsAsMap().containsKey('BillingCity'));

        EchoGetRecords.Request a=baseRequest();
        EchoGetRecords.Request b=baseRequest();
        a.criteriaJson='{"logic":"AND","conditions":[{"field":"AnnualRevenue","op":"ge","slot":1,"binding":"numeric"},'+
            '{"field":"BillingCity","op":"in","slot":2,"binding":"inputList"}]}';
        b.criteriaJson=a.criteriaJson;
        a.numeric1=200; b.numeric1=100;
        a.inputList2=new List<String>{'Berlin','Bonn'};
        b.inputList2=new List<String>{'Berlin'};
        queryStart=Limits.getQueries();
        answers=EchoGetRecords.run(new List<EchoGetRecords.Request>{a,b});
        Assert.areEqual(EchoStore.current().source()==null?1:0,Limits.getQueries()-queryStart);
        Set<Id> leftIds=new Set<Id>(), rightIds=new Set<Id>();
        for(SObject row:answers[0].matches) leftIds.add(row.Id);
        for(SObject row:answers[1].matches) rightIds.add(row.Id);
        Assert.areEqual(new Set<Id>{shop.Id,west.Id},leftIds);
        Assert.areEqual(new Set<Id>{shop.Id,east.Id},rightIds);
        a.inputList2.clear();
        Assert.areEqual(0,fetch(a).size());
        a.criteriaJson=a.criteriaJson.replace('"in"','"notIn"');
        Assert.areEqual(2,fetch(a).size());
        a.inputList2.add('Berlin');
        Assert.areEqual(west.Id,fetch(a)[0].Id);

        // A combined query can retrieve both children. Each interview owns only one.
        a.criteriaJson=b.criteriaJson;
        a.inputList2=new List<String>{'Berlin','Bonn'};
        a.numeric1=50;
        for(EchoGetRecords.Request scoped:new List<EchoGetRecords.Request>{a,b}){
            scoped.scopeMode='RELATED';
            scoped.sourceField='Id';
            scoped.matchField='ParentId';
        }
        a.records=new List<SObject>{hq};
        b.records=new List<SObject>{east};
        answers=EchoGetRecords.run(new List<EchoGetRecords.Request>{a,b});
        Assert.areEqual(1,answers[0].matches.size());
        Assert.areEqual(1,answers[1].matches.size());
        Assert.areEqual(east.Id,answers[0].matches[0].Id);
        Assert.areEqual(shop.Id,answers[1].matches[0].Id);

        EchoGetRecords.Request pathRequest=baseRequest();
        pathRequest.criteriaJson='{"logic":"AND","conditions":[{"field":"Parent.Parent.BillingCity","op":"eq","value":"Paris"}]}';
        List<SObject> viaParent=fetch(pathRequest);
        Assert.areEqual(1,viaParent.size());
        Assert.areEqual(shop.Id,viaParent[0].Id);
        Assert.isFalse(viaParent[0].getPopulatedFieldsAsMap().containsKey('Parent'));
        pathRequest.criteriaJson='{"logic":"AND","conditions":[{"field":"ParentId","op":"in","slot":1,"binding":"inputList"}]}';
        pathRequest.inputList1=new List<String>{String.valueOf(hq.Id)};
        Assert.areEqual(east.Id,fetch(pathRequest)[0].Id);

        EchoGetRecords.Request typed=baseRequest();
        typed.numericList1=new List<Decimal>{300,100};
        typed.criteriaJson='{"logic":"AND","conditions":[{"field":"AnnualRevenue","op":"in","slot":1,"binding":"numericList"}]}';
        Assert.areEqual(2,fetch(typed).size());
    }
    @IsTest static void bulkResourcesInMemory(){
        Echo db=Echo.start();
        try { advancedScenarios(); } finally { db.stop(); }
    }
    @IsTest static void bulkResourcesNative(){ advancedScenarios(); }
    @IsTest static void typedDatesAndBooleans(){
        EchoGetRecords.Request r=baseRequest();
        r.targetObject='Task';
        r.fields='Subject';
        r.criteriaJson='{"logic":"AND","conditions":[{"field":"ActivityDate","op":"ge","slot":1,"binding":"date"},'+
            '{"field":"IsClosed","op":"eq","slot":2,"binding":"boolean"}]}';
        r.date1=Date.newInstance(2025,1,1);
        r.boolean2=false;
        Echo db=Echo.start();
        try {
            // IsClosed is read-only. Supply fixture values without depending on org-specific Task statuses.
            List<Task> fixtures=(List<Task>)JSON.deserialize(
                '[{"Subject":"Old","ActivityDate":"2024-12-31","IsClosed":false},'+
                '{"Subject":"New","ActivityDate":"2025-01-01","IsClosed":false},'+
                '{"Subject":"Other","ActivityDate":"2025-01-01","IsClosed":true}]', List<Task>.class);
            EchoRecordFilter plan=new EchoRecordFilter(Task.SObjectType.getDescribe().fields.getMap(),
                r.criteriaJson,new Map<String,Object>{'date1'=>r.date1,'boolean2'=>r.boolean2},null,null,'');
            Assert.isFalse(plan.matches(fixtures[0]));
            Assert.isTrue(plan.matches(fixtures[1]));
            Assert.isFalse(plan.matches(fixtures[2]));
            // Exercise the invocable's typed bindings without projecting a read-only field.
            Assert.areEqual(0,fetch(r).size());
        } finally { db.stop(); }
        r.criteriaJson=r.criteriaJson.replace('"date"','"numeric"');
        mustReject(r);
        r=baseRequest();
        r.criteriaJson='{"logic":"AND","conditions":[{"field":"Parent.Parent.Parent.Parent.Name","op":"eq","value":"HQ"}]}';
        mustReject(r);
        r.criteriaJson=r.criteriaJson.replace('Parent.Parent.Parent.Parent.Name','Parent.Name FROM Account');
        mustReject(r);
    }
    @IsTest static void twoHundredInterviewValues(){
        Echo db=Echo.start();
        try {
            List<Account> rows=new List<Account>();
            List<EchoGetRecords.Request> requests=new List<EchoGetRecords.Request>();
            for(Integer i=0;i<200;i++){
                rows.add(new Account(Name='Branch '+i,BillingCity='City '+i));
                requests.add(cityRequest('City '+i));
            }
            db.insertRecords(rows);
            List<EchoGetRecords.Result> answers=EchoGetRecords.run(requests);
            Assert.areEqual(200,answers.size());
            for(Integer i=0;i<200;i++){
                Assert.areEqual(1,answers[i].matches.size());
                Assert.areEqual(rows[i].Id,answers[i].matches[0].Id);
            }
        } finally { db.stop(); }
    }
}
