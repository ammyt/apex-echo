public inherited sharing class EchoFlow {
    @TestVisible private static EchoContext active;
    private static Exception writeFailure;
    public static void write(List<EchoWrite.Request> batch) {
        try {
            EchoWrite.applyWrites(batch);
        } catch (Exception ex) {
            if (active!=null) writeFailure=ex;
            throw ex;
        }
    }
    // One interview per action and trigger batch. Each flow receives a typed collection.
    public static void run(EchoAction__mdt action, EchoContext ctx) {
        runInterview(action,ctx,null);
    }

    // Only tests can supply an interview double. The public entry always uses Salesforce.
    @TestVisible private static void runInterview(EchoAction__mdt action, EchoContext ctx, System.Callable substitute) {
        List<SObject> inputRows = (List<SObject>)Type.forName('List<' + ctx.objectName + '>').newInstance();
        for (SObject item : ctx.rows) inputRows.add(item.clone(true,true,false,false));
        Map<String,Object> inputs = new Map<String,Object>{'recordsIn' => inputRows};
        if (action.IncludePrior__c) {
            List<SObject> oldRows = (List<SObject>)Type.forName('List<' + ctx.objectName + '>').newInstance();
            for (SObject item : ctx.oldRecords) oldRows.add(item.clone(true,true,false,false));
            inputs.put('recordsPrior',oldRows);
        }
        Flow.Interview interview;
        if (substitute==null) interview=Flow.Interview.createInterview(action.FlowName__c,inputs);
        EchoContext previous = active;
        Exception previousFailure = writeFailure;
        writeFailure = null;
        active = ctx;
        try {
            if (substitute==null) interview.start();
            else substitute.call(action.FlowName__c,inputs);
            if (writeFailure!=null) throw writeFailure;
        } catch (Exception ex) {
            if (writeFailure!=null) throw writeFailure;
            throw ex;
        } finally {
            writeFailure = previousFailure;
            active = previous;
        }
    }

    public static void applyChanges(List<SObject> changed,String fields) {
        EchoBeforeSave.Request req=new EchoBeforeSave.Request();
        req.records=changed; req.fields=fields;
        applyRequest(req);
    }
    public static void applyRequest(EchoBeforeSave.Request req) {
        List<SObject> changed=req.records;
        String fields=req.fields;
        Boolean strict=EchoActionAccess.resolve(req.executionMode)==EchoActionAccess.USER_MODE;
        if (active == null || active.phase != 'BEFORE' ||
            (active.operation != 'INSERT' && active.operation != 'UPDATE')) {
            throw new EchoEngine.ConfigurationException('Update Triggering Records requires a registered before-insert or before-update Flow.');
        }
        if (changed == null || changed.size()!=active.rows.size() || String.isBlank(fields)) {
            throw new EchoEngine.ConfigurationException('Choose fields and pass every triggering record once in its original order.');
        }
        Schema.DescribeSObjectResult target = active.rows[0].getSObjectType().getDescribe();
        if (strict && !(active.operation=='INSERT' ? target.isCreateable() : target.isUpdateable()))
            throw new EchoEngine.ConfigurationException('Cannot write triggering object');
        Map<String,Schema.SObjectField> allowed = active.rows[0].getSObjectType().getDescribe().fields.getMap();
        Set<String> names = new Set<String>();
        for (String token : fields.split(',')) {
            Schema.SObjectField field = allowed.get(token.trim());
            if (field==null || token.trim()=='Id') throw new EchoEngine.ConfigurationException('Invalid field '+token);
            Schema.DescribeFieldResult info = field.getDescribe();
            if (info.isCalculated() || info.isAutoNumber() ||
                (strict && !(active.operation=='INSERT' ? info.isCreateable() : info.isUpdateable()))) {
                throw new EchoEngine.ConfigurationException('Cannot set field '+token);
            }
            names.add(info.getName());
        }
        if (names.isEmpty()) throw new EchoEngine.ConfigurationException('Select at least one field');
        for (Integer i=0;i<changed.size();i++) {
            SObject item = changed[i];
            if (item==null || item.getSObjectType()!=active.rows[i].getSObjectType() || item.Id!=active.rows[i].Id) {
                throw new EchoEngine.ConfigurationException('Wrong object or record order at row '+i);
            }
        }
        for (Integer i=0;i<changed.size();i++) {
            for (String f : names) active.rows[i].put(f,changed[i].get(f));
        }
    }
}
