@IsTest
public class Echo implements IEchoStore {
    public enum Stage { BEFORE, VALIDATION, AFTER }
    public enum ActionType { FLOW, APEX, VALIDATION }
    public class MemoryException extends Exception {}
    public class RejectedException extends Exception {}
    private Map<Id,SObject> data = new Map<Id,SObject>();
    private Integer serial = 0;
    private Integer queries, statements, affected;
    private Integer traceStart;
    private EchoBudget limitsBudget;
    public EchoTrace history {get; private set;}
    public void enableTracing(){enableTracing(EchoTrace.Level.DETAILED);}
    public void enableTracing(EchoTrace.Level setting){active();history.configure(setting);}
    public EchoBudget budget(){
        active();
        if(limitsBudget==null) limitsBudget=new EchoBudget(history);
        return limitsBudget;
    }
    public void assertWithinBudget(){
        active();
        Assert.isNotNull(limitsBudget,'Set a budget first');
        limitsBudget.verify();
    }
    public EchoExpect expect(Schema.SObjectType token){active();Assert.isNotNull(token);return new EchoExpect(this,token);}
    public EchoExpect expectAction(String name){active();Assert.isFalse(String.isBlank(name));return new EchoExpect(this,name);}
    public EchoMocks whenInserted(Schema.SObjectType token){
        EchoMocks fields=new EchoMocks();
        mockBeforeInsert(token,fields);
        return fields;
    }
    public void mockBeforeInsert(Schema.SObjectType token,IEchoAction handler){mockAction(token,'INSERT','BEFORE',handler);}
    public void mockAction(Schema.SObjectType token,String op,String stage,IEchoAction handler){
        active();
        if(nesting!=0 || handler==null || token==null || !new Set<String>{'INSERT','UPDATE','DELETE'}.contains(op)
            || !new Set<String>{'BEFORE','AFTER'}.contains(stage)) throw new MemoryException('Invalid mock registration');
        String key=token.getDescribe().getName()+':'+op+':'+stage;
        if(!EchoEngine.mocks.containsKey(key)) EchoEngine.mocks.put(key,new List<IEchoAction>());
        EchoEngine.mocks.get(key).add(handler);
    }
    private Boolean priorCaching;
    public void disableCaching() {
        active();
        EchoCache.setEnabled(false);
    }
    private Map<Id,SObject> assigned = new Map<Id,SObject>();
    private Integer nesting = 0;
    private Echo() {
        resetReadStats();
        queries = Limits.getQueries();
        statements = Limits.getDmlStatements();
        affected = Limits.getDmlRows();
        traceStart = EchoEngine.trace.size();
    }
    public static Echo start() {
        if (EchoStore.selected != null) throw new MemoryException('Already started');
        Echo db = new Echo();
        db.history=EchoTrace.start(EchoTrace.Level.BASIC);
        EchoEngine.mocks=new Map<String,List<IEchoAction>>();
        db.priorCaching=EchoCache.isEnabled();
        EchoCache.clear();
        EchoStore.selected = db;
        return db;
    }
    private EchoPersona persona;
    public void asPersona(EchoPersona actor) {
        if (actor == null) throw new MemoryException('Use clearPersona() to restore the default.');
        switchActor(actor.copy());
    }
    public void clearPersona() { switchActor(null); }
    private void switchActor(EchoPersona actor) {
        active();
        if (nesting != 0) throw new MemoryException('Cannot switch personas during a write.');
        EchoCache.clear();
        persona = actor;
        EchoStore.simulation = actor;
        EchoStore.simulationSystem = actor == null ? null : new SystemAdapter(this);
    }
    // Explicit system access applies only to this operation, never to nested actions.
    private class SystemAdapter implements IEchoStore, EchoSelectorSource {
        private Echo db;
        public SystemAdapter(Echo session) { db = session; }
        public void insertRecords(List<SObject> rows) { db.write('INSERT',rows,true); }
        public void updateRecords(List<SObject> rows) { db.write('UPDATE',rows,true); }
        public void deleteRecords(List<SObject> rows) { db.write('DELETE',rows,true); }
        public EchoSelectorSource source() { return this; }
        public List<SObject> fetchRows(String api, String projection, List<String> conditions,
                Map<String,Object> bindings, String sortField, Integer cap) {
            return db.readRows(api,projection,conditions,bindings,sortField,cap,true);
        }
    }
    public void stop() {
        if (EchoStore.selected !== this || nesting != 0) throw new MemoryException('Invalid scope');
        if (persona != null) clearPersona();
        history.stop();
        EchoEngine.mocks=null;
        EchoCache.setEnabled(priorCaching);
        resetActions();
        EchoStore.selected = null;
        assertNoDatabaseAccess();
    }
    public void assertNoDatabaseAccess() {
        Assert.areEqual(queries,Limits.getQueries(),'Unexpected SOQL');
        Assert.areEqual(statements,Limits.getDmlStatements(),'Unexpected DML');
        Assert.areEqual(affected,Limits.getDmlRows(),'Unexpected DML rows');
    }
    private void active() {
        if (EchoStore.selected !== this) throw new MemoryException('Inactive memory scope');
    }
    public void disable(ActionType kind) {
        active();
        if (kind == null) throw new MemoryException('Action type is required');
        EchoEngine.disabledTypes.add(kind.name());
    }
    public void disableAction(String name) { active(); EchoEngine.disabledNames.add(name); }
    public void disable(Stage phase) {
        active();
        if (phase == null) throw new MemoryException('Stage is required');
        EchoEngine.disabledPhases.add(phase.name());
    }
    public void disable(ActionType kind, Stage phase) {
        active();
        if (kind == null || phase == null) throw new MemoryException('Action type and stage are required');
        if ((kind == ActionType.VALIDATION) != (phase == Stage.VALIDATION))
            throw new MemoryException('Invalid action type and stage: ' + kind.name() + ' / ' + phase.name());
        EchoEngine.disabledPairs.add(kind.name() + ':' + phase.name());
    }
    public void enableOnly(Set<String> names) { active(); EchoEngine.onlyNames = names.clone(); }
    public void resetActions() {
        active();
        EchoEngine.disabledNames.clear();
        EchoEngine.disabledTypes.clear();
        EchoEngine.disabledPhases.clear();
        EchoEngine.disabledPairs.clear();
        EchoEngine.onlyNames = null;
    }
    public List<String> trace() {
        List<String> names = new List<String>();
        for (Integer i=traceStart; i<EchoEngine.trace.size(); i++) names.add(EchoEngine.trace[i]);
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
    public Integer count(Schema.SObjectType kind) {
        Integer total=0;
        for(SObject item:data.values()) if(item.getSObjectType()==kind) total++;
        return total;
    }
    private class NameSort implements Comparator<SObject> {
        private Boolean descending;
        public NameSort(Boolean reverseOrder) { descending = reverseOrder; }
        public Integer compare(SObject a, SObject b) {
            String leftName = (String)a.get('Name'), rightName = (String)b.get('Name');
            Integer delta = leftName == rightName ? 0 : (leftName == null ? -1 :
                (rightName == null ? 1 : leftName.toLowerCase().compareTo(rightName.toLowerCase())));
            return descending ? -delta : delta;
        }
    }

    // Indexes hold IDs only. Raw SObjects stay inside this store until selection is complete.
    private static final Pattern FILTER_PATTERN=Pattern.compile('(?i)^([a-z0-9_]+)\\s*(=|IN)\\s*:([a-z0-9_]+)$');
    private Map<String,Map<Id,List<Id>>> indexes=new Map<String,Map<Id,List<Id>>>();
    public Integer indexBuilds {get; private set;}
    public Integer scannedRows {get; private set;}
    public Integer candidateRows {get; private set;}
    public Integer returnedRows {get; private set;}
    public void resetReadStats() {
        indexBuilds=0;
        scannedRows=0;
        candidateRows=0;
        returnedRows=0;
    }
    private Map<Id,List<Id>> indexFor(Schema.SObjectType kind,String fieldName) {
        String key=kind.getDescribe().getName()+'.'+fieldName;
        if(!indexes.containsKey(key)){
            if(indexes.size()>=8) indexes.clear();
            Map<Id,List<Id>> buckets=new Map<Id,List<Id>>();
            scannedRows+=data.size();
            indexBuilds++;
            for(SObject item:data.values()){
                if(item.getSObjectType()!=kind) continue;
                Id parentId=(Id)item.get(fieldName);
                if(parentId==null) continue;
                if(!buckets.containsKey(parentId)) buckets.put(parentId,new List<Id>());
                buckets.get(parentId).add(item.Id);
            }
            indexes.put(key,buckets);
        }
        return indexes.get(key);
    }
    private class Predicate {
        String column;
        Object rhs;
        Boolean membership;
        Boolean accepts(SObject row) {
            Object value=row.get(column);
            return membership ? ((Set<Id>)rhs).contains((Id)value) : value==rhs;
        }
    }
    public List<SObject> selectRows(String apiName,String projection,List<String> conditions,
            Map<String,Object> bindings,String sortField,Integer cap) {
        return readRows(apiName,projection,conditions,bindings,sortField,cap,false);
    }
    private List<SObject> readRows(String apiName,String projection,List<String> conditions,
            Map<String,Object> bindings,String sortField,Integer cap,Boolean elevated) {
        active();
        Schema.SObjectType kind=EchoDescribe.resolve(apiName);
        if(kind==null) throw new MemoryException('Unknown object '+apiName);
        Map<String,Schema.SObjectField> fields=kind.getDescribe().fields.getMap();
        Boolean enforce = persona != null && !elevated;
        String api = kind.getDescribe().getName();
        if (enforce) {
            persona.requireAccess('READ',api,null);
            if (String.isBlank(projection)) throw new MemoryException('Specify fields with over() for persona reads.');
            if (sortField != null) persona.requireAccess('READ',api,'Name');
        }
        List<Predicate> filters=new List<Predicate>();
        Predicate seed;
        Set<Id> keys;
        for(String clause:conditions){
            Matcher m=FILTER_PATTERN.matcher(clause.trim());
            if(!m.matches() || !fields.containsKey(m.group(1)) || !bindings.containsKey(m.group(3)))
                throw new MemoryException('Unsupported filter or missing bind '+clause);
            Schema.DescribeFieldResult info=fields.get(m.group(1)).getDescribe();
            if (enforce) persona.requireAccess('READ',api,info.getName());
            Boolean isKey=info.getType()==Schema.DisplayType.ID || info.getType()==Schema.DisplayType.REFERENCE;
            Predicate term=new Predicate();
            term.column=info.getName();
            term.rhs=bindings.get(m.group(3));
            term.membership=m.group(2)=='IN';
            if(term.membership && (!isKey || !(term.rhs instanceof Set<Id>)))
                throw new MemoryException('IN requires an ID or lookup field and Set<Id>');
            filters.add(term);
            if(!isKey || (seed!=null && seed.column=='Id')) continue;
            Set<Id> valuesToMatch;
            if(term.membership) valuesToMatch=(Set<Id>)term.rhs;
            else if(term.rhs instanceof Id) valuesToMatch=new Set<Id>{(Id)term.rhs};
            if(valuesToMatch!=null && !valuesToMatch.contains(null)){
                seed=term;
                keys=valuesToMatch;
            }
        }
        List<SObject> found=new List<SObject>();
        if(seed==null){
            scannedRows+=data.size();
            for(SObject item:data.values()) if(item.getSObjectType()==kind) found.add(item);
        } else if(seed.column=='Id'){
            for(Id key:keys){
                SObject item=data.get(key);
                if(item!=null && item.getSObjectType()==kind) found.add(item);
            }
        } else if(!keys.isEmpty()){
            Map<Id,List<Id>> buckets=indexFor(kind,seed.column);
            for(Id key:keys){
                List<Id> bucket=buckets.get(key);
                if(bucket!=null) for(Id childId:bucket) found.add(data.get(childId));
            }
        }
        candidateRows+=found.size();
        for(Predicate term:filters){
            if(term===seed) continue;
            List<SObject> matches=new List<SObject>();
            for(SObject item:found) if(term.accepts(item)) matches.add(item);
            found=matches;
        }
        if (sortField != null) {
            String sortKey = sortField.trim().toUpperCase();
            if (!fields.containsKey('Name') || !new Set<String>{'NAME','NAME ASC','NAME DESC'}.contains(sortKey)) {
                throw new Echo.MemoryException('Unsupported order ' + sortField);
            }
            found.sort(new NameSort(sortKey == 'NAME DESC'));
        }
        if (cap != null && cap < 0) throw new Echo.MemoryException('Negative limit');
        List<String> selected = new List<String>();
        List<List<String>> paths=new List<List<String>>();
        Map<String,String> lookups = new Map<String,String>();
        if (projection != null) {
            for (String token : projection.split(',')) {
                String field = token.trim();
                if (fields.containsKey(field)) {
                    if (enforce) persona.requireAccess('READ',api,fields.get(field).getDescribe().getName());
                    if(field!='Id') selected.add(field);
                    continue;
                }
                // Resolve each prefix once for the complete result set.
                List<String> path=field.split('\\.');
                if(path.size()<2 || path.size()>4) throw new Echo.MemoryException('Unsupported projection '+field);
                Schema.SObjectType parentKind=kind;
                String prefix='';
                for(Integer j=0;j<path.size()-1;j++){
                    prefix+=path[j]+'.';
                    Schema.DescribeFieldResult link=EchoRecordFilter.parentLink(parentKind.getDescribe().fields.getMap(),path[j],!elevated);
                    lookups.put(prefix,link.getName());
                    parentKind=link.getReferenceTo()[0];
                }
                if(!parentKind.getDescribe().fields.getMap().containsKey(path[path.size()-1]))
                    throw new Echo.MemoryException('Unsupported projection '+field);
                if (enforce) persona.requireAccess('READ',parentKind.getDescribe().getName(),path[path.size()-1]);
                paths.add(path);
            }
        }
        // Preserve the concrete list type for casts such as (List<Account>).
        List<SObject> outputRows = (List<SObject>)Type.forName('List<' +
            kind.getDescribe().getName() + '>').newInstance();
        for (SObject row : found) {
            if (cap != null && outputRows.size() >= cap) break;
            if (projection == null) {
                outputRows.add(row.clone(true,true,false,false));
                continue;
            }
            SObject projected = kind.newSObject(row.Id);
            for(String field:selected) projected.put(field,row.get(field));
            for(List<String> path:paths){
                SObject currentRow=row,stub=projected;
                String prefix='';
                for(Integer j=0;j<path.size()-1;j++){
                    prefix+=path[j]+'.';
                    Id parentId=(Id)currentRow.get(lookups.get(prefix));
                    currentRow=parentId==null?null:data.get(parentId);
                    if(currentRow==null) break;
                    if(stub.getSObject(path[j])==null) stub.putSObject(path[j],currentRow.getSObjectType().newSObject(parentId));
                    stub=stub.getSObject(path[j]);
                }
                String leaf=path[path.size()-1];
                if(currentRow!=null && leaf!='Id') stub.put(leaf,currentRow.get(leaf));
            }
            outputRows.add(projected);
        }
        returnedRows+=outputRows.size();
        return outputRows;
    }

    public EchoSelectorSource source() { return new EchoMemorySource(this); }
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
        write(op,batch,false);
    }
    private void write(String op, List<SObject> batch, Boolean elevated) {
        active();
        if (batch.isEmpty()) return;
        // Check the whole input before dispatching even the first chunk.
        if (persona != null && !elevated) {
            Schema.SObjectType target = batch[0].getSObjectType();
            String api = target.getDescribe().getName();
            persona.requireAccess(op,api,null);
            if (op != 'DELETE') {
                Set<String> supplied = new Set<String>();
                for (SObject row : batch) {
                    if (row.getSObjectType()!=target) throw new MemoryException('Mixed types');
                    supplied.addAll(row.getPopulatedFieldsAsMap().keySet());
                }
                for (String col : supplied) persona.requireAccess(op,api,col);
            }
        }
        EchoCache.clear();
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
                EchoEngine.dispatch(op,'BEFORE',working,oldMap);
                EchoEngine.dispatch(op,'VALIDATION',working,oldMap);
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
                indexes.clear();
                EchoCache.clear();
                EchoEngine.dispatch(op,'AFTER',working,oldMap);
                checkRows(working);
            }
            assertNoDatabaseAccess();
            success = true;
        } finally {
            EchoCache.clear();
            nesting--;
            if (!success) {
                data = prior;
                indexes.clear();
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
