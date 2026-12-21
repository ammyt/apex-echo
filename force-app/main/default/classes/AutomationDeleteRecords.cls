public with sharing class AutomationDeleteRecords {
    public class Request {
        @InvocableVariable(required=true label='Record collection')
        public List<SObject> records;
    }
    @InvocableMethod(label='Automation - Delete Records' category='Automation' description='Use one collection after the loop. Supply existing records with IDs.')
    public static void run(List<Request> requests) {
        List<AutomationWrite.Request> batch = new List<AutomationWrite.Request>();
        for (Request req : requests) {
            AutomationWrite.Request item = new AutomationWrite.Request();
            item.operation = 'DELETE';
            item.records = req.records;
            batch.add(item);
        }
        AutomationFlow.write(batch);
    }
}
