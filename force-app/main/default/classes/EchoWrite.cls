// One operation and one concrete object type per Flow action element.
public with sharing class EchoWrite {
    public class Request {
        public String operation;
        public String executionMode;
        public List<SObject> records;
    }
    public static void applyWrites(List<Request> requests) {
        if (requests.isEmpty()) return;
        String mode=EchoActionAccess.resolve(requests[0].executionMode);
        String op = requests[0].operation;
        List<SObject> batch = new List<SObject>();
        for (Request req : requests) {
            if (EchoActionAccess.normalize(req.executionMode)!=mode) throw new EchoEngine.ConfigurationException('Mixed execution modes');
            if (op != req.operation) throw new EchoEngine.ConfigurationException('Mixed operations');
            if (req.records != null) batch.addAll(req.records);
        }
        if (batch.isEmpty()) return;
        for (SObject item : batch) {
            if (item.getSObjectType()!=batch[0].getSObjectType()) throw new EchoEngine.ConfigurationException('Mixed record types');
        }
        if (mode==EchoActionAccess.SYSTEM_WITHOUT_SHARING) new BroadWrite().save(op,batch);
        else new Writer().save(mode==EchoActionAccess.USER_MODE ? EchoStore.current() : EchoStore.systemMode(),op,batch);
    }
    private without sharing class BroadWrite {
        public void save(String op,List<SObject> rows) { new Writer().save(EchoStore.systemMode(),op,rows); }
    }
    private inherited sharing class Writer {
        public void save(IEchoStore store,String op,List<SObject> rows) {
            if (op=='INSERT') store.insertRecords(rows);
            else if (op=='UPDATE') store.updateRecords(rows);
            else if (op=='DELETE') store.deleteRecords(rows);
            else throw new EchoEngine.ConfigurationException('Unsupported operation');
        }
    }
}
