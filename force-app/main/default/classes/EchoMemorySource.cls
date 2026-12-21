@IsTest
public class EchoMemorySource implements EchoSelectorSource {
    private Echo db;
    public EchoMemorySource(Echo store) { db = store; }

    public List<SObject> fetchRows(String apiName, String projection, List<String> conditions,
            Map<String,Object> bindings, String sortField, Integer cap) {
        return db.selectRows(apiName,projection,conditions,bindings,sortField,cap);
    }
}
