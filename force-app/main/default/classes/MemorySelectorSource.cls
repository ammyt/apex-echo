@IsTest
public class MemorySelectorSource implements SelectorSource {
    private InMemoryDatabase db;
    public MemorySelectorSource(InMemoryDatabase store) { db = store; }

    public List<SObject> fetchRows(String apiName, String projection, List<String> conditions,
            Map<String,Object> bindings, String sortField, Integer cap) {
        return db.selectRows(apiName,projection,conditions,bindings,sortField,cap);
    }
}
