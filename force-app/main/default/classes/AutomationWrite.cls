// One operation and one concrete object type per Flow action element.
public with sharing class AutomationWrite {
    public class Request {
        public String operation;
        public List<SObject> records;
    }
    public static void applyWrites(List<Request> requests) {
        if (requests.isEmpty()) return;
        String op = requests[0].operation;
        List<SObject> batch = new List<SObject>();
        for (Request req : requests) {
            if (op != req.operation) throw new AutomationEngine.ConfigurationException('Mixed operations');
            if (req.records != null) batch.addAll(req.records);
        }
        if (batch.isEmpty()) return;
        for (SObject item : batch) {
            if (item.getSObjectType()!=batch[0].getSObjectType()) throw new AutomationEngine.ConfigurationException('Mixed record types');
        }
        if (op == 'INSERT') DataStore.current().insertRecords(batch);
        else if (op == 'UPDATE') DataStore.current().updateRecords(batch);
        else if (op == 'DELETE') DataStore.current().deleteRecords(batch);
        else throw new AutomationEngine.ConfigurationException('Unsupported operation');
    }
}
