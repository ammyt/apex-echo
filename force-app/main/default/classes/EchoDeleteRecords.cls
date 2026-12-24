public with sharing class EchoDeleteRecords {
    public class Request {
        @InvocableVariable(label='Execution Context' description='Defaults to User Mode. Elevated modes require the matching Echo permission.')
        public String executionMode;
        @InvocableVariable(required=true label='Record collection')
        public List<SObject> records;
    }
    @InvocableMethod(configurationEditor='c-echo-write-editor' label='Echo - Delete Records' category='Echo' description='Use one collection after the loop. Supply existing records with IDs.')
    public static void run(List<Request> requests) {
        List<EchoWrite.Request> batch = new List<EchoWrite.Request>();
        for (Request req : requests) {
            EchoWrite.Request item = new EchoWrite.Request();
            item.operation = 'DELETE';
            item.records = req.records;
            item.executionMode = req.executionMode;
            batch.add(item);
        }
        EchoFlow.write(batch);
    }
}
