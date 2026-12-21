public with sharing class AutomationCreateRecords {
    public class Request {
        @InvocableVariable(required=true label='Record collection')
        public List<SObject> records;
    }
    @InvocableMethod(label='Automation - Create Records' category='Automation' description='Use one collection after the loop. Supply new records without IDs.')
    public static void run(List<Request> requests) {
        List<AutomationWrite.Request> batch = new List<AutomationWrite.Request>();
        for (Request req : requests) {
            AutomationWrite.Request item = new AutomationWrite.Request();
            item.operation = 'INSERT';
            item.records = req.records;
            batch.add(item);
        }
        AutomationFlow.write(batch);
    }
}
