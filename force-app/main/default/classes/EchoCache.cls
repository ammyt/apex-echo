// Transaction-local cache for complete ID and lookup reads. No caller-supplied rows.
public with sharing class EchoCache {
    public class Stats {
        public Integer requests=0, hits=0, misses=0, bypasses=0, fetches=0;
        public Integer systemHits=0, systemFills=0, systemBypasses=0;
        public Integer systemColumnsFetched=0; // Sum of non-Id columns across system fills.
        public Integer relatedHits=0, relatedFetches=0, relatedKeys=0, relatedRows=0;
        public Integer loadedIds=0, invalidations=0, cachedRecords=0, negativeRecords=0;
    }
    private class Entry {
        SObject row;
        // Never merge system fields into the user-visible projection. Eviction removes both.
        SObject systemRow;
        Set<String> systemLoaded; // Includes selected nulls. Never shared with the user entry.
        Set<String> loaded; // Shared immutable projection until enrichment.
    }
    private static final Integer MAX_IDS=1000;
    private static final Integer MAX_FIELDS=40;
    private static final Set<String> UNSUPPORTED=new Set<String>{'BASE64','ADDRESS','LOCATION','ANYTYPE'};
    private static final Pattern BY_KEY = Pattern.compile('(?i)^\\s*([a-zA-Z][a-zA-Z0-9_]*)\\s*(IN\\s+|=\\s*):([a-zA-Z][a-zA-Z0-9_]*)\\s*$');
    private static Map<Id,Entry> entries=new Map<Id,Entry>();
    private static Map<String,Map<Id,List<SObject>>> related=new Map<String,Map<Id,List<SObject>>>();
    private static Integer bucketCount=0, childCount=0;
    private static Stats counters=new Stats();
    private static Id actor;
    private static IEchoStore store;
    private static Integer writes;
    private static Boolean enabled=true;

    private static void syncContext() {
        IEchoStore currentStore=EchoStore.current();
        Integer nowWrites=Limits.getDmlStatements();
        if (actor!=UserInfo.getUserId() || store!==currentStore || writes!=nowWrites) {
            clear();
            actor=UserInfo.getUserId();
            store=currentStore;
            writes=nowWrites;
        }
    }
    public static void clear() {
        if (!entries.isEmpty() || bucketCount>0) counters.invalidations++;
        clearRelated();
        entries.clear();
    }
    private static void clearRelated(){
        related.clear();
        bucketCount=0;
        childCount=0;
    }
    public static void invalidate(Set<Id> ids) {
        if (ids==null) return;
        Integer beforeSize=entries.size();
        Boolean hadRelated=bucketCount>0;
        clearRelated();
        for (Id key : ids) entries.remove(key);
        if (hadRelated || beforeSize!=entries.size()) counters.invalidations++;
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
    public static Integer hitCount(){return counters.hits;}
    public static Stats stats() {
        syncContext();
        Stats copy=(Stats)JSON.deserialize(JSON.serialize(counters),Stats.class);
        for (Entry entryValue : entries.values()) {
            if (entryValue.row==null) copy.negativeRecords++;
            else copy.cachedRecords++;
        }
        copy.relatedKeys=bucketCount;
        copy.relatedRows=childCount;
        return copy;
    }
    public static void prefetch(Schema.SObjectType kind,Set<Id> ids,Set<String> fields) {
        if (!enabled || ids==null || ids.isEmpty()) return;
        String api=kind.getDescribe().getName();
        Set<String> cols=new Set<String>{'Id'};
        for (String name : fields) {
            Schema.SObjectField f=EchoDescribe.fieldFor(api,name);
            if (f==null) throw new EchoEngine.ConfigurationException('Invalid prefetch field '+name);
            cols.add(f.getDescribe().getName());
        }
        EchoSelector.of(api).over(String.join(new List<String>(cols),','))
            .filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>ids}).executeQuery();
    }

    // A positive user read proves membership only for that ID, actor and store.
    // Unknown, negative and lookup results cannot establish complete system membership.
    public inherited sharing class SystemReader {
        public List<SObject> tryRead(String api,String projection,List<String> conditions,
                Map<String,Object> binds,Boolean forceRead) {
            syncContext();
            counters.requests++;
            List<SObject> result=readVisible(api,projection,conditions,binds,forceRead);
            if (result==null) {
                counters.systemBypasses++;
                counters.bypasses++;
            }
            return result;
        }
        private List<SObject> readVisible(String api,String projection,List<String> conditions,
                Map<String,Object> binds,Boolean forceRead) {
            if (!enabled || entries.isEmpty() || conditions.size()!=1 || binds.size()!=1 ||
                String.isBlank(projection) || projection.endsWith(',') || highHeap()) return null;
            Matcher matchKey=BY_KEY.matcher(conditions[0]);
            if (!matchKey.matches() || matchKey.group(1)!='Id') return null;
            Object bound=binds.get(matchKey.group(3));
            Set<Id> ids;
            if (matchKey.group(2).trim()=='IN' && bound instanceof Set<Id>) ids=(Set<Id>)bound;
            else if (matchKey.group(2).trim()=='=' && bound instanceof Id) ids=new Set<Id>{(Id)bound};
            if (ids==null || ids.isEmpty() || ids.size()>MAX_IDS || ids.contains(null)) return null;
            if (forceRead==true) { invalidate(ids); return null; }
            Schema.SObjectType kind=EchoDescribe.resolve(api);
            if (kind==null || !kind.getDescribe().isQueryable()) return null;
            String canonical=kind.getDescribe().getName();
            Set<String> cols=new Set<String>();
            for (String token:projection.split(',')) {
                Schema.SObjectField field=EchoDescribe.fieldFor(canonical,token.trim());
                if (field==null) return null;
                Schema.DescribeFieldResult d=field.getDescribe();
                if (!d.getName().equalsIgnoreCase(token.trim()) || d.isCalculated() || d.isEncrypted() ||
                    UNSUPPORTED.contains(String.valueOf(d.getType()).toUpperCase()) ||
                    d.getLength()>4000 || !cols.add(d.getName())) return null;
            }
            cols.add('Id');
            if (cols.size()>MAX_FIELDS) return null;
            // Make one bulk request for the union of missing columns on incomplete IDs.
            Set<String> needed=new Set<String>{'Id'};
            Set<Id> missing=new Set<Id>();
            for (Id key:ids) {
                Entry item=entries.get(key);
                if (item==null || item.row==null || key.getSObjectType()!=kind) return null;
                if (item.systemLoaded==null) {
                    missing.add(key);
                    if (needed.size()!=cols.size()) needed.addAll(cols);
                } else if (!item.systemLoaded.containsAll(cols)) {
                    Integer width=item.systemLoaded.size();
                    for (String col:cols) {
                        if (!item.systemLoaded.contains(col)) {
                            needed.add(col);
                            width++;
                        }
                    }
                    if (width>MAX_FIELDS) return null;
                    missing.add(key);
                }
            }
            if (missing.isEmpty()) {
                counters.hits++;
                counters.systemHits++;
            } else {
                counters.misses++;
                counters.fetches++;
                counters.loadedIds+=missing.size();
                counters.systemColumnsFetched+=needed.size()-1;
                String selected=String.join(new List<String>(needed),',');
                EchoSelectorSource provider=EchoStore.systemMode().source();
                Map<String,Object> params=new Map<String,Object>{'ids'=>missing};
                List<SObject> found;
                if (provider!=null) {
                    found=provider.fetchRows(canonical,selected,new List<String>{'Id IN :ids'},params,null,null);
                } else {
                    String soql='SELECT '+selected+' FROM '+canonical+' WHERE Id IN :ids';
                    found=Database.queryWithBinds(soql,params,AccessLevel.SYSTEM_MODE);
                }
                // A partial projection cannot answer the original query after a visibility change.
                Set<Id> remaining=missing.clone();
                for (SObject fresh:found) {
                    if (!remaining.remove(fresh.Id)) { invalidate(ids); return null; }
                }
                if (!remaining.isEmpty()) { invalidate(ids); return null; }
                for (SObject fresh:found) {
                    Entry target=entries.get(fresh.Id);
                    if (target.systemLoaded==null) {
                        target.systemRow=fresh;
                        target.systemLoaded=needed; // Immutable until copied on enrichment.
                    } else {
                        SObject combined=target.systemRow.clone(true,false,true,true);
                        Set<String> merged=target.systemLoaded.clone();
                        for (String col:needed) {
                            if (merged.add(col)) combined.put(col,fresh.get(col));
                        }
                        target.systemRow=combined;
                        target.systemLoaded=merged;
                    }
                }
                counters.systemFills++;
            }
            List<SObject> output=(List<SObject>)Type.forName('List<'+canonical+'>').newInstance();
            for (Id key:ids) {
                Entry item=entries.get(key);
                if (item.systemLoaded.size()==cols.size()) {
                    output.add(item.systemRow.clone(true,false,true,true));
                } else {
                    output.add(project(kind,cols,item.systemRow));
                }
            }
            if (highHeap()) clear();
            return output;
        }
    }

    // A null return requests normal execution with the original query and binds.
    public static List<SObject> tryRead(String api,String projection,List<String> conditions,
            Map<String,Object> binds,Boolean forceRead) {
        syncContext();
        counters.requests++;
        List<SObject> result;
        if (enabled && projection!=null && conditions.size()==1 && binds.size()==1) {
            Matcher m=BY_KEY.matcher(conditions[0]);
            if (m.matches()) {
                Object value=binds.get(m.group(3));
                Set<Id> ids;
                if (m.group(2).trim()=='IN' && value instanceof Set<Id>) ids=(Set<Id>)value;
                else if (m.group(2).trim()=='=' && value instanceof Id) ids=new Set<Id>{(Id)value};
                if (ids!=null && !ids.isEmpty() && ids.size()<=MAX_IDS && !ids.contains(null))
                    result=readKeys(api,projection,m.group(1),ids,forceRead);
            }
        }
        if (result==null) counters.bypasses++;
        return result;
    }
    private static List<SObject> readKeys(String api,String projection,String keyField,Set<Id> ids,Boolean forceRead) {
        Schema.SObjectType kind=EchoDescribe.resolve(api);
        if (kind==null || !EchoStore.readable(kind.getDescribe()) || !kind.getDescribe().isQueryable()) return null;
        String objectName=kind.getDescribe().getName();
        if (keyField!='Id') {
            Schema.SObjectField token=EchoDescribe.fieldFor(objectName,keyField);
            if(token==null) return null;
            Schema.DescribeFieldResult lookup=token.getDescribe();
            if(lookup.getType()!=Schema.DisplayType.REFERENCE || !EchoStore.readable(lookup) ||
                !lookup.isFilterable() || lookup.isCalculated()) return null;
            keyField=lookup.getName();
        }
        Set<String> wanted=new Set<String>();
        if (projection.endsWith(',')) return null;
        for (String col : projection.split(',')) {
            Schema.SObjectField f=EchoDescribe.fieldFor(objectName,col.trim());
            if (f==null) return null;
            Schema.DescribeFieldResult d=f.getDescribe();
            String family=String.valueOf(d.getType()).toUpperCase();
            if (!EchoStore.readable(d) || d.isCalculated() || d.isEncrypted() ||
                UNSUPPORTED.contains(family) ||
                d.getLength()>4000 || !wanted.add(d.getName())) return null;
        }
        wanted.add('Id');
        if (wanted.size()>MAX_FIELDS) return null;
        if(highHeap()) { clear(); return null; }
        if(keyField!='Id') return readRelated(kind,objectName,keyField,wanted,ids,forceRead);
        if (forceRead==true) invalidate(ids);
        Set<Id> missing=new Set<Id>();
        Set<String> cols=new Set<String>{'Id'};
        Boolean allNew=true,exact=true;
        for (Id key : ids) {
            if(key.getSObjectType()!=kind) return null;
            Entry item=entries.get(key);
            if(item!=null) allNew=false;
            if (item==null) {
                missing.add(key);
                if(cols.size()!=wanted.size()) cols.addAll(wanted);
            } else if(item.row!=null && item.loaded.containsAll(wanted)) {
                if(item.loaded.size()!=wanted.size()) exact=false;
            } else if(item.row!=null) {
                if(!wanted.containsAll(item.loaded)) exact=false;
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
            List<SObject> rows=(List<SObject>)EchoSelector.of(objectName).over(selected)
                .filter('Id IN :keys').bindParams(new Map<String,Object>{'keys'=>missing})
                .withoutCache().executeQuery();
            // The first complete load needs no second per-ID projection loop.
            if(allNew && (entries.size()+childCount+ids.size()>MAX_IDS || highHeap())) return rows;
            Set<Id> absent=missing.clone();
            for (SObject row : rows) {
                absent.remove(row.Id);
                Entry item=entries.get(row.Id);
                if (item==null) {
                    item=new Entry();
                    item.row=row;
                    item.loaded=cols;
                    entries.put(row.Id,item);
                } else {
                    for (String name : cols) if (name!='Id') item.row.put(name,row.get(name));
                    item.loaded=item.loaded.clone();
                    item.loaded.addAll(cols);
                }
            }
            for (Id key : absent) entries.put(key,new Entry());
            if(allNew) {
                if(highHeap()) { clear(); return rows; }
                return rows.deepClone(true,true,true);
            }
        }
        List<SObject> output=(List<SObject>)Type.forName('List<'+objectName+'>').newInstance();
        Boolean oversize=entries.size()+childCount>MAX_IDS;
        List<String> visible;
        if(!exact){
            visible=new List<String>(wanted);
            visible.remove(visible.indexOf('Id'));
        }
        for (Id key : ids) {
            Entry item=entries.get(key);
            if (item.row==null) continue;
            if (item.loaded.size()>MAX_FIELDS) oversize=true;
            if (exact) {
                output.add(item.row);
            } else if (item.loaded.size()==wanted.size()) {
                output.add(item.row.clone(true,false,true,true));
            } else {
                SObject projected=kind.newSObject(key);
                for(String name:visible) projected.put(name,item.row.get(name));
                output.add(projected);
            }
        }
        if (oversize || highHeap()) { clear(); return output; }
        if(exact) return output.deepClone(true,true,true);
        return output;
    }
    private static Boolean highHeap() {
        return Limits.getHeapSize()>Limits.getLimitHeapSize()*0.65;
    }

    // Only a single unbounded lookup predicate can establish complete membership.
    // Buckets are scoped to a canonical projection, including empty parent results.
    private static List<SObject> readRelated(Schema.SObjectType kind,String api,String keyField,
            Set<String> wanted,Set<Id> ids,Boolean forceRead) {
        if(forceRead==true) clear();
        List<String> columns=new List<String>(wanted);
        columns.sort();
        String signature=api+':'+keyField+':'+String.join(columns,',');
        Map<Id,List<SObject>> buckets=related.get(signature);
        if(buckets==null) buckets=new Map<Id,List<SObject>>();
        Set<Id> missing=ids.clone();
        missing.removeAll(buckets.keySet());
        Boolean hideKey=!wanted.contains(keyField);
        if(missing.isEmpty()){
            counters.hits++;
            counters.relatedHits++;
        } else {
            counters.misses++;
            counters.fetches++;
            counters.relatedFetches++;
            counters.loadedIds+=missing.size();
            if(hideKey) columns.add(keyField);
            List<SObject> found=(List<SObject>)EchoSelector.of(api).over(String.join(columns,','))
                .filter(keyField+' IN :parents').bindParams(new Map<String,Object>{'parents'=>missing})
                .withoutCache().executeQuery();
            if(missing.size()==ids.size() && (found.size()+entries.size()+childCount>MAX_IDS || highHeap())) {
                if(!hideKey) return found;
                // Strip the extra grouping field even when we decline to cache the result.
                List<SObject> detached=(List<SObject>)Type.forName('List<'+api+'>').newInstance();
                for(SObject row:found) detached.add(project(kind,wanted,row));
                return detached;
            }
            // Commit a complete batch only after building it successfully.
            Map<Id,List<SObject>> added=new Map<Id,List<SObject>>();
            for(Id parentId:missing) added.put(parentId,new List<SObject>());
            for(SObject row:found) added.get((Id)row.get(keyField)).add(row);
            buckets.putAll(added);
            related.put(signature,buckets);
            bucketCount+=missing.size();
            childCount+=found.size();
        }
        List<SObject> output=(List<SObject>)Type.forName('List<'+api+'>').newInstance();
        if(hideKey){
            for(Id parentId:ids) {
                for(SObject row:buckets.get(parentId)){
                    output.add(project(kind,wanted,row));
                }
            }
        } else {
            for(Id parentId:ids) for(SObject row:buckets.get(parentId)) output.add(row);
        }
        if(bucketCount>MAX_IDS || childCount+entries.size()>MAX_IDS || highHeap()) {
            clearRelated();
            return output;
        }
        if(hideKey) return output;
        return output.deepClone(true,true,true);
    }
    private static SObject project(Schema.SObjectType kind,Set<String> wanted,SObject row){
        SObject copy=kind.newSObject(row.Id);
        for(String col:wanted) if(col!='Id') copy.put(col,row.get(col));
        return copy;
    }
}
