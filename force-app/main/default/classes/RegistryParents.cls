public with sharing class RegistryParents {
    private Schema.SObjectType kind;
    private String foreignKey;
    private String relationship;
    private Set<String> projection = new Set<String>{'Id'};
    private Map<String,RegistryParents> children = new Map<String,RegistryParents>();
    private static Map<String,Map<String,Schema.DescribeFieldResult>> links =
        new Map<String,Map<String,Schema.DescribeFieldResult>>();

    public RegistryParents(Schema.SObjectType objectType) { kind = objectType; }

    private Schema.DescribeFieldResult lookup(String name) {
        String api = kind.getDescribe().getName();
        if (!links.containsKey(api)) {
            Map<String,Schema.DescribeFieldResult> fields = new Map<String,Schema.DescribeFieldResult>();
            for (Schema.SObjectField f : kind.getDescribe().fields.getMap().values()) {
                Schema.DescribeFieldResult info = f.getDescribe();
                if (info.getType()==Schema.DisplayType.REFERENCE && info.getRelationshipName() != null && info.getReferenceTo().size() == 1) {
                    fields.put(info.getRelationshipName().toLowerCase(),info);
                }
            }
            links.put(api,fields);
        }
        Schema.DescribeFieldResult result = links.get(api).get(name.toLowerCase());
        if (result == null) throw new AutomationEngine.ConfigurationException('Unknown or polymorphic relationship ' + api + '.' + name);
        return result;
    }

    public void addPath(String path) {
        List<String> parts = path.split('\\.');
        if (parts.size() > 4) throw new AutomationEngine.ConfigurationException('Maximum three parent hops per path');
        RegistryParents node = this;
        for (Integer i=0;i<parts.size()-1;i++) {
            String key = parts[i].toLowerCase();
            if (!node.children.containsKey(key)) {
                Schema.DescribeFieldResult link = node.lookup(key);
                RegistryParents child = new RegistryParents(link.getReferenceTo()[0]);
                child.foreignKey = link.getName();
                child.relationship = link.getRelationshipName();
                node.projection.add(child.foreignKey);
                node.children.put(key,child);
            }
            node = node.children.get(key);
        }
        Schema.SObjectField leaf = node.kind.getDescribe().fields.getMap().get(parts[parts.size()-1]);
        if (leaf == null) throw new AutomationEngine.ConfigurationException('Unknown field ' + path);
        node.projection.add(leaf.getDescribe().getName());
    }
    public Integer edges() {
        Integer total = children.size();
        for (RegistryParents child : children.values()) total += child.edges();
        return total;
    }
    public List<SObject> prepare(List<SObject> records) {
        if (children.isEmpty()) return records;
        List<SObject> copies = new List<SObject>();
        for (SObject item : records) copies.add(item.clone(true,true,true,true));
        attach(copies);
        return copies;
    }
    private void attach(List<SObject> rows) {
        for (RegistryParents child : children.values()) {
            Set<Id> ids = new Set<Id>();
            for (SObject row : rows) {
                Id fk = (Id)row.get(child.foreignKey);
                if (fk != null) ids.add(fk);
            }
            Map<Id,SObject> found = new Map<Id,SObject>();
            if (!ids.isEmpty()) {
                String api = child.kind.getDescribe().getName();
                String cols = String.join(new List<String>(child.projection),',');
                List<SObject> parents = (List<SObject>)Selector.of(api).over(cols)
                    .filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>ids}).executeQuery();
                if (parents.size() != ids.size()) throw new AutomationEngine.ConfigurationException('Missing or inaccessible parent for '+child.relationship);
                child.attach(parents);
                for (SObject parent : parents) found.put(parent.Id,parent);
            }
            for (SObject row : rows) row.putSObject(child.relationship,found.get((Id)row.get(child.foreignKey)));
        }
    }
}
