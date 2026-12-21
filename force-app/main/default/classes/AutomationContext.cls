public inherited sharing class AutomationContext {
    public String objectName;
    public String operation;
    public String phase;
    public List<SObject> rows;
    public List<SObject> newRecords = new List<SObject>();
    public List<SObject> oldRecords = new List<SObject>();
    public Map<Id,SObject> oldMap;
    public Map<Id,SObject> newMap;
    public IDataStore store;
    public AutomationContext(String op, String stage, List<SObject> selected, Map<Id,SObject> prior) {
        rows = selected;
        operation = op;
        phase = stage;
        objectName = selected[0].getSObjectType().getDescribe().getName();
        store = DataStore.current();
        if (op != 'DELETE') newRecords = selected;
        if (prior != null) {
            oldMap = new Map<Id,SObject>();
            for (SObject item : selected) {
                oldMap.put(item.Id,prior.get(item.Id));
                oldRecords.add(prior.get(item.Id));
            }
        }
        if (op != 'DELETE' && !(op == 'INSERT' && stage != 'AFTER')) {
            newMap = new Map<Id,SObject>(selected);
        }
    }
}
