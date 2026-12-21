public inherited sharing class AutomationFlow {
    @TestVisible private static AutomationContext active;
    private static Exception writeFailure;
    public static void write(List<AutomationWrite.Request> batch) {
        try {
            AutomationWrite.applyWrites(batch);
        } catch (Exception ex) {
            if (active!=null) writeFailure=ex;
            throw ex;
        }
    }
    // One interview per action and trigger batch. Each flow receives a typed collection.
    public static void run(AutomationAction__mdt action, AutomationContext ctx) {
        List<SObject> inputRows = (List<SObject>)Type.forName('List<' + ctx.objectName + '>').newInstance();
        for (SObject item : ctx.rows) inputRows.add(item.clone(true,true,false,false));
        Map<String,Object> inputs = new Map<String,Object>{'recordsIn' => inputRows};
        if (action.IncludePrior__c) {
            List<SObject> oldRows = (List<SObject>)Type.forName('List<' + ctx.objectName + '>').newInstance();
            for (SObject item : ctx.oldRecords) oldRows.add(item.clone(true,true,false,false));
            inputs.put('recordsPrior',oldRows);
        }
        Flow.Interview interview = Flow.Interview.createInterview(action.FlowName__c,inputs);
        AutomationContext previous = active;
        Exception previousFailure = writeFailure;
        writeFailure = null;
        active = ctx;
        try {
            interview.start();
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
        if (active == null || active.phase != 'BEFORE' ||
            (active.operation != 'INSERT' && active.operation != 'UPDATE')) {
            throw new AutomationEngine.ConfigurationException('Update Triggering Records requires a registered before-insert or before-update Flow.');
        }
        if (changed == null || changed.size()!=active.rows.size() || String.isBlank(fields)) {
            throw new AutomationEngine.ConfigurationException('Choose fields and pass every triggering record once in its original order.');
        }
        Map<String,Schema.SObjectField> allowed = active.rows[0].getSObjectType().getDescribe().fields.getMap();
        Set<String> names = new Set<String>();
        for (String token : fields.split(',')) {
            Schema.SObjectField field = allowed.get(token.trim());
            if (field==null || token.trim()=='Id') throw new AutomationEngine.ConfigurationException('Invalid field '+token);
            Schema.DescribeFieldResult info = field.getDescribe();
            if (info.isCalculated() || info.isAutoNumber() ||
                !(active.operation=='INSERT' ? info.isCreateable() : info.isUpdateable())) {
                throw new AutomationEngine.ConfigurationException('Cannot set field '+token);
            }
            names.add(info.getName());
        }
        if (names.isEmpty()) throw new AutomationEngine.ConfigurationException('Select at least one field');
        for (Integer i=0;i<changed.size();i++) {
            SObject item = changed[i];
            if (item==null || item.getSObjectType()!=active.rows[i].getSObjectType() || item.Id!=active.rows[i].Id) {
                throw new AutomationEngine.ConfigurationException('Wrong object or record order at row '+i);
            }
        }
        for (Integer i=0;i<changed.size();i++) {
            for (String f : names) active.rows[i].put(f,changed[i].get(f));
        }
    }
}
