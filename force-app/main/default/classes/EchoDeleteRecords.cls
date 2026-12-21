public with sharing class EchoDeleteRecords {
    public class Request {
        @InvocableVariable(required=true label='Record collection')
        public List<SObject> records;
    }
    @InvocableMethod(label='Echo - Delete Records' category='Echo' description='Use one collection after the loop. Supply existing records with IDs.')
    public static void run(List<Request> requests) {
        List<EchoWrite.Request> batch = new List<EchoWrite.Request>();
        for (Request req : requests) {
            EchoWrite.Request item = new EchoWrite.Request();
            item.operation = 'DELETE';
            item.records = req.records;
            batch.add(item);
        }
        EchoFlow.write(batch);
    }
}
