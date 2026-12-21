@IsTest
public class InMemoryDatabase implements IDataStore {
    public class MemoryException extends Exception {}
    public class RejectedException extends Exception {}
    private Map<Id,SObject> data = new Map<Id,SObject>();
    private Integer serial = 0;
    private Integer queries, statements, affected;
    private Integer traceStart;
    private Boolean priorCaching;
    public void disableCaching() {
        active();
        AutomationCache.setEnabled(false);
    }
    private Map<Id,SObject> assigned = new Map<Id,SObject>();
    private Integer nesting = 0;
    private InMemoryDatabase() {
        queries = Limits.getQueries();
        statements = Limits.getDmlStatements();
        affected = Limits.getDmlRows();
        traceStart = AutomationEngine.trace.size();
    }
    public static InMemoryDatabase start() {
        if (DataStore.selected != null) throw new MemoryException('Already started');
        InMemoryDatabase db = new InMemoryDatabase();
        db.priorCaching=AutomationCache.isEnabled();
        AutomationCache.clear();
        DataStore.selected = db;
        return db;
    }
    public void stop() {
        if (DataStore.selected !== this || nesting != 0) throw new MemoryException('Invalid scope');
        AutomationCache.setEnabled(priorCaching);
        DataStore.selected = null;
        AutomationEngine.disabledNames.clear();
        AutomationEngine.disabledTypes.clear();
        AutomationEngine.disabledPhases.clear();
        AutomationEngine.onlyNames = null;
        assertNoDatabaseAccess();
    }
    public void assertNoDatabaseAccess() {
        Assert.areEqual(queries,Limits.getQueries(),'Unexpected SOQL');
        Assert.areEqual(statements,Limits.getDmlStatements(),'Unexpected DML');
        Assert.areEqual(affected,Limits.getDmlRows(),'Unexpected DML rows');
    }
    private void active() {
        if (DataStore.selected !== this) throw new MemoryException('Inactive memory scope');
    }
    public void disable(AutomationEngine.ActionType kind) {
        active(); AutomationEngine.disabledTypes.add(kind.name());
    }
    public void disableAction(String name) { active(); AutomationEngine.disabledNames.add(name); }
    public void disableStage(String phase) {
        active();
        if (!new Set<String>{'BEFORE','VALIDATION','AFTER'}.contains(phase)) throw new MemoryException(phase);
        AutomationEngine.disabledPhases.add(phase);
    }
    public void enableOnly(Set<String> names) { active(); AutomationEngine.onlyNames = names.clone(); }
    public void resetActions() {
        active();
        AutomationEngine.disabledNames.clear();
        AutomationEngine.disabledTypes.clear();
        AutomationEngine.disabledPhases.clear();
        AutomationEngine.onlyNames = null;
    }
    public List<String> trace() {
        List<String> names = new List<String>();
        for (Integer i=traceStart; i<AutomationEngine.trace.size(); i++) names.add(AutomationEngine.trace[i]);
        return names;
    }
    public SObject findById(Id key) {
        return data.containsKey(key) ? data.get(key).clone(true,true,false,false) : null;
    }
    public List<SObject> allRows(Schema.SObjectType kind) {
        List<SObject> found = new List<SObject>();
        for (SObject item : data.values()) if (item.getSObjectType() == kind) found.add(findById(item.Id));
        return found;
    }
    public Integer count(Schema.SObjectType kind) { return allRows(kind).size(); }
    public SelectorSource source() { return new MemorySelectorSource(this); }
    public void insertRecords(List<SObject> rows) { write('INSERT',rows); }
    public void updateRecords(List<SObject> rows) { write('UPDATE',rows); }
    public void deleteRecords(List<SObject> rows) { write('DELETE',rows); }
    private void checkRows(List<SObject> rows) {
        List<String> errors = new List<String>();
        for (SObject item : rows) {
            for (Database.Error e : item.getErrors()) errors.add(e.getMessage());
        }
        if (!errors.isEmpty()) throw new RejectedException(String.join(errors,' | '));
    }
    private void write(String op, List<SObject> batch) {
        active();
        if (batch.isEmpty()) return;
        AutomationCache.clear();
        Map<Id,SObject> prior = data;
        Set<Id> previouslyAssigned = assigned.keySet().clone();
        data = data.clone();
        Boolean success = false;
        nesting++;
        try {
            Schema.SObjectType kind = batch[0].getSObjectType();
            String prefix = kind.getDescribe().getKeyPrefix();
            if (prefix == null) throw new MemoryException('No key prefix');
            Set<Id> seen = new Set<Id>();
            for (Integer offsetIndex=0; offsetIndex<batch.size(); offsetIndex+=200) {
                List<SObject> working = new List<SObject>();
                Map<Id,SObject> oldMap = op == 'INSERT' ? null : new Map<Id,SObject>();
                for (Integer j=offsetIndex; j<Math.min(batch.size(),offsetIndex+200); j++) {
                    SObject input = batch[j];
                    if (input.getSObjectType() != kind) throw new MemoryException('Mixed types');
                    if (op == 'INSERT') {
                        if (input.Id != null) throw new MemoryException('ID on insert');
                        working.add(input.clone(false,true,false,false));
                    } else {
                        if (!data.containsKey(input.Id) || !seen.add(input.Id)) throw new MemoryException('Missing or duplicate ID');
                        SObject original = findById(input.Id);
                        oldMap.put(input.Id,original);
                        SObject draft = op == 'DELETE' ? original : findById(input.Id);
                        if (op == 'UPDATE') {
                            Map<String,Object> fields = input.getPopulatedFieldsAsMap();
                            for (String f : fields.keySet()) if (f != 'Id') draft.put(f,fields.get(f));
                        }
                        working.add(draft);
                    }
                }
                AutomationEngine.dispatch(op,'BEFORE',working,oldMap);
                AutomationEngine.dispatch(op,'VALIDATION',working,oldMap);
                checkRows(working);
                for (Integer i=0; i<working.size(); i++) {
                    SObject draft = working[i];
                    SObject input = batch[offsetIndex+i];
                    if (op == 'INSERT') {
                        if (input.Id != null) throw new MemoryException('Repeated input reference');
                        serial++;
                        draft.Id = Id.valueOf(prefix + String.valueOf(serial).leftPad(12,'0'));
                        input.Id = draft.Id;
                        assigned.put(draft.Id,input);
                    } else if (draft.Id != input.Id) throw new MemoryException('ID changed');
                    if (op == 'DELETE') data.remove(draft.Id);
                    else data.put(draft.Id,draft.clone(true,true,false,false));
                }
                AutomationCache.clear();
                AutomationEngine.dispatch(op,'AFTER',working,oldMap);
                checkRows(working);
            }
            assertNoDatabaseAccess();
            success = true;
        } finally {
            AutomationCache.clear();
            nesting--;
            if (!success) {
                data = prior;
                for (Id key : assigned.keySet().clone()) {
                    if (!previouslyAssigned.contains(key)) {
                        SObject original = assigned.remove(key);
                        original.Id = null;
                    }
                }
            }
            if (nesting == 0) assigned.clear();
        }
    }
}
