// Transaction-local cache for complete primary-key reads only. No caller-supplied rows.
public with sharing class AutomationCache {
    public class Stats {
        public Integer requests=0, hits=0, misses=0, bypasses=0, fetches=0;
        public Integer loadedIds=0, invalidations=0, cachedRecords=0, negativeRecords=0;
    }
    private class Entry {
        SObject row;
        Set<String> loaded = new Set<String>();
    }
    private static final Integer MAX_IDS=1000;
    private static final Integer MAX_FIELDS=40;
    private static final Pattern BY_ID = Pattern.compile('(?i)^\\s*Id\\s*(IN\\s+|=\\s*):([a-zA-Z][a-zA-Z0-9_]*)\\s*$');
    private static Map<Id,Entry> entries=new Map<Id,Entry>();
    private static Stats counters=new Stats();
    private static Id actor;
    private static IDataStore store;
    private static Integer writes;
    private static Boolean enabled=true;

    private static void syncContext() {
        IDataStore currentStore=DataStore.current();
        Integer nowWrites=Limits.getDmlStatements();
        if (actor!=UserInfo.getUserId() || store!==currentStore || writes!=nowWrites) {
            clear();
            actor=UserInfo.getUserId();
            store=currentStore;
            writes=nowWrites;
        }
    }
    public static void clear() {
        if (!entries.isEmpty()) counters.invalidations++;
        entries.clear();
    }
    public static void invalidate(Set<Id> ids) {
        if (ids==null) return;
        Integer beforeSize=entries.size();
        for (Id key : ids) entries.remove(key);
        if (beforeSize!=entries.size()) counters.invalidations++;
    }
    public static void invalidate(Schema.SObjectType kind) {
        Set<Id> keys=new Set<Id>();
        for (Id key : entries.keySet()) if (key.getSObjectType()==kind) keys.add(key);
        invalidate(keys);
    }
    public static void setEnabled(Boolean value) {
        clear();
        enabled=value==true;
    }
    public static Boolean isEnabled() { return enabled; }
    public static void resetStats() { counters=new Stats(); }
    public static Stats stats() {
        syncContext();
        Stats copy=(Stats)JSON.deserialize(JSON.serialize(counters),Stats.class);
        for (Entry entryValue : entries.values()) {
            if (entryValue.row==null) copy.negativeRecords++;
            else copy.cachedRecords++;
        }
        return copy;
    }
    public static void prefetch(Schema.SObjectType kind,Set<Id> ids,Set<String> fields) {
        if (!enabled || ids==null || ids.isEmpty()) return;
        String api=kind.getDescribe().getName();
        Set<String> cols=new Set<String>{'Id'};
        for (String name : fields) {
            Schema.SObjectField f=SelectorDescribe.fieldFor(api,name);
            if (f==null) throw new AutomationEngine.ConfigurationException('Invalid prefetch field '+name);
            cols.add(f.getDescribe().getName());
        }
        Selector.of(api).over(String.join(new List<String>(cols),','))
            .filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>ids}).executeQuery();
    }

    // A null return requests normal execution with the original query and binds.
    public static List<SObject> tryRead(String api,String projection,List<String> conditions,
            Map<String,Object> binds,Boolean forceRead) {
        syncContext();
        counters.requests++;
        List<SObject> result;
        if (enabled && projection!=null && conditions.size()==1 && binds.size()==1) {
            Matcher m=BY_ID.matcher(conditions[0]);
            if (m.matches()) {
                Object value=binds.get(m.group(2));
                Set<Id> ids;
                if (m.group(1).trim()=='IN' && value instanceof Set<Id>) ids=(Set<Id>)value;
                else if (m.group(1).trim()=='=' && value instanceof Id) ids=new Set<Id>{(Id)value};
                if (ids!=null && !ids.isEmpty() && ids.size()<=MAX_IDS && !ids.contains(null))
                    result=readIds(api,projection,ids,forceRead);
            }
        }
        if (result==null) counters.bypasses++;
        return result;
    }
    private static List<SObject> readIds(String api,String projection,Set<Id> ids,Boolean forceRead) {
        Schema.SObjectType kind=SelectorDescribe.resolve(api);
        if (kind==null || !kind.getDescribe().isAccessible() || !kind.getDescribe().isQueryable()) return null;
        String objectName=kind.getDescribe().getName();
        for (Id key : ids) if (key.getSObjectType()!=kind) return null;
        Set<String> wanted=new Set<String>();
        if (projection.endsWith(',')) return null;
        for (String col : projection.split(',')) {
            Schema.SObjectField f=SelectorDescribe.fieldFor(objectName,col.trim());
            if (f==null) return null;
            Schema.DescribeFieldResult d=f.getDescribe();
            String family=String.valueOf(d.getType()).toUpperCase();
            if (!d.isAccessible() || d.isCalculated() || d.isEncrypted() ||
                new Set<String>{'BASE64','ADDRESS','LOCATION','ANYTYPE'}.contains(family) ||
                d.getLength()>4000 || !wanted.add(d.getName())) return null;
        }
        wanted.add('Id');
        if (wanted.size()>MAX_FIELDS) return null;
        if (forceRead==true) invalidate(ids);
        Set<Id> missing=new Set<Id>();
        Set<String> cols=new Set<String>{'Id'};
        for (Id key : ids) {
            Entry item=entries.get(key);
            if (item==null) {
                missing.add(key);
                cols.addAll(wanted);
            } else if (item.row!=null && !item.loaded.containsAll(wanted)) {
                missing.add(key);
                for (String col : wanted) if (!item.loaded.contains(col)) cols.add(col);
            }
        }
        if (missing.isEmpty()) counters.hits++;
        else {
            counters.misses++;
            counters.fetches++;
            counters.loadedIds+=missing.size();
            String selected=String.join(new List<String>(cols),',');
            // Keep the existing selector as the only read boundary for both providers.
            List<SObject> rows=(List<SObject>)Selector.of(objectName).over(selected)
                .filter('Id IN :keys').bindParams(new Map<String,Object>{'keys'=>missing})
                .withoutCache().executeQuery();
            Set<Id> absent=missing.clone();
            for (SObject row : rows) {
                absent.remove(row.Id);
                Entry item=entries.get(row.Id);
                if (item==null) {
                    item=new Entry();
                    item.row=row;
                    entries.put(row.Id,item);
                } else {
                    for (String name : cols) if (name!='Id') item.row.put(name,row.get(name));
                }
                item.loaded.addAll(cols);
            }
            for (Id key : absent) entries.put(key,new Entry());
        }
        List<SObject> output=(List<SObject>)Type.forName('List<'+objectName+'>').newInstance();
        Boolean oversize=entries.size()>MAX_IDS;
        for (Id key : ids) {
            Entry item=entries.get(key);
            if (item.row==null) continue;
            if (item.loaded.size()>MAX_FIELDS) oversize=true;
            if (item.loaded.size()==wanted.size()) {
                output.add(item.row.clone(true,true,true,true));
            } else {
                SObject projected=kind.newSObject(key);
                for (String name : wanted) if (name!='Id') projected.put(name,item.row.get(name));
                output.add(projected);
            }
        }
        if (oversize || Limits.getHeapSize()>Limits.getLimitHeapSize()*0.65) clear();
        return output;
    }
}
