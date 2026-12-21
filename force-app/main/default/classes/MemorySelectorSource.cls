@IsTest
public class MemorySelectorSource implements SelectorSource {
    private InMemoryDatabase db;
    public MemorySelectorSource(InMemoryDatabase store) { db = store; }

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

    public List<SObject> fetchRows(String apiName, String projection, List<String> conditions,
            Map<String,Object> bindings, String sortField, Integer cap) {
        Schema.SObjectType kind = Schema.getGlobalDescribe().get(apiName);
        Map<String,Schema.SObjectField> fields = kind.getDescribe().fields.getMap();
        List<SObject> found = db.allRows(kind);
        for (String clause : conditions) {
            Matcher m = Pattern.compile('(?i)^([a-z0-9_]+)\\s*(=|IN)\\s*:([a-z0-9_]+)$').matcher(clause.trim());
            if (!m.matches() || !fields.containsKey(m.group(1)) || !bindings.containsKey(m.group(3))) {
                throw new InMemoryDatabase.MemoryException('Unsupported filter or missing bind ' + clause);
            }
            Object value = bindings.get(m.group(3));
            Boolean membership = m.group(2) == 'IN';
            Schema.DisplayType fieldType = fields.get(m.group(1)).getDescribe().getType();
            if (membership && (fieldType != Schema.DisplayType.ID && fieldType != Schema.DisplayType.REFERENCE)) {
                throw new InMemoryDatabase.MemoryException('IN requires an ID or lookup field');
            }
            if (membership && !(value instanceof Set<Id>)) {
                throw new InMemoryDatabase.MemoryException('IN requires Set<Id>');
            }
            List<SObject> matches = new List<SObject>();
            for (SObject row : found) {
                Object actual = row.get(m.group(1));
                if (membership ? ((Set<Id>)value).contains((Id)actual) : actual == value) matches.add(row);
            }
            found = matches;
        }
        if (sortField != null) {
            String sortKey = sortField.trim().toUpperCase();
            if (!fields.containsKey('Name') || !new Set<String>{'NAME','NAME ASC','NAME DESC'}.contains(sortKey)) {
                throw new InMemoryDatabase.MemoryException('Unsupported order ' + sortField);
            }
            found.sort(new NameSort(sortKey == 'NAME DESC'));
        }
        if (cap != null && cap < 0) throw new InMemoryDatabase.MemoryException('Negative limit');
        List<String> selected = new List<String>();
        Map<String,String> lookups = new Map<String,String>();
        if (projection != null) {
            for (String token : projection.split(',')) {
                String field = token.trim();
                if (fields.containsKey(field)) {
                    selected.add(field);
                    continue;
                }
                // Resolve each prefix once for the complete result set.
                List<String> path=field.split('\\.');
                if(path.size()<2 || path.size()>4) throw new InMemoryDatabase.MemoryException('Unsupported projection '+field);
                Schema.SObjectType parentKind=kind;
                String prefix='';
                for(Integer j=0;j<path.size()-1;j++){
                    prefix+=path[j]+'.';
                    Schema.DescribeFieldResult link=AutomationRecordFilter.parentLink(parentKind.getDescribe().fields.getMap(),path[j]);
                    lookups.put(prefix,link.getName());
                    parentKind=link.getReferenceTo()[0];
                }
                if(!parentKind.getDescribe().fields.getMap().containsKey(path[path.size()-1]))
                    throw new InMemoryDatabase.MemoryException('Unsupported projection '+field);
                selected.add(field);
            }
        }
        // Preserve the concrete list type for casts such as (List<Account>).
        List<SObject> outputRows = (List<SObject>)Type.forName('List<' +
            kind.getDescribe().getName() + '>').newInstance();
        for (SObject row : found) {
            if (cap != null && outputRows.size() >= cap) break;
            if (projection == null) {
                outputRows.add(row);
                continue;
            }
            SObject projected = kind.newSObject(row.Id);
            for (String field : selected) {
                if (!field.contains('.')) {
                    if (field != 'Id') projected.put(field,row.get(field));
                    continue;
                }
                List<String> path = field.split('\\.');
                SObject currentRow=row,stub=projected;
                String prefix='';
                for(Integer j=0;j<path.size()-1;j++){
                    prefix+=path[j]+'.';
                    Id parentId=(Id)currentRow.get(lookups.get(prefix));
                    currentRow=parentId==null?null:db.findById(parentId);
                    if(currentRow==null) break;
                    if(stub.getSObject(path[j])==null) stub.putSObject(path[j],currentRow.getSObjectType().newSObject(parentId));
                    stub=stub.getSObject(path[j]);
                }
                String leaf=path[path.size()-1];
                if(currentRow!=null && leaf!='Id') stub.put(leaf,currentRow.get(leaf));
            }
            outputRows.add(projected);
        }
        return outputRows;
    }
}
