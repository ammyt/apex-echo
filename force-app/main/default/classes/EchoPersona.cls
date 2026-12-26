/** Test-only grant list. A session installs a copy, never the mutable builder. */
@IsTest
public class EchoPersona implements EchoStore.Policy {
    public class AccessDeniedException extends Exception {}
    public class ConfigurationException extends Exception {}
    public String label {get; private set;}
    private Set<String> grants = new Set<String>();
    // Contributions never change after import. A copy owns its membership map.
    private Map<String,Set<String>> sources = new Map<String,Set<String>>();
    private Set<String> denied = new Set<String>();

    private EchoPersona(String value) {
        if (String.isBlank(value)) throw new ConfigurationException('Give the persona a name.');
        label = value.trim();
    }
    public static EchoPersona named(String value) { return new EchoPersona(value); }
    public EchoPersona copy() { return copy(label); }
    public EchoPersona copy(String newName) {
        EchoPersona result = named(newName);
        result.grants = grants.clone();
        result.denied = denied.clone();
        result.sources = sources.clone();
        return result;
    }
    private Boolean includesGrant(String key) {
        if (denied.contains(key)) return false;
        if (grants.contains(key)) return true;
        for (Set<String> contribution : sources.values()) {
            if (contribution.contains(key)) return true;
        }
        return false;
    }
    private static String token(String op, String api, String field) {
        return op + '/' + api.toLowerCase() + '/' + (field == null ? '' : field.toLowerCase());
    }
    private static String canonical(String api) {
        Schema.SObjectType kind = EchoDescribe.resolve(api);
        if (kind == null) throw new ConfigurationException('Unknown object ' + api);
        return kind.getDescribe().getName();
    }
    private EchoPersona allow(String op, String api) {
        grants.add(token(op, canonical(api), null));
        return this;
    }
    public EchoPersona allowRead(String api) { return allow('READ',api); }
    public EchoPersona allowCreate(String api) { return allow('INSERT',api); }
    public EchoPersona allowUpdate(String api) { return allow('UPDATE',api); }
    public EchoPersona allowDelete(String api) { return allow('DELETE',api); }

    private EchoPersona fieldsFor(String api, String csv, Set<String> operations, Boolean removeGrant) {
        String objectName = canonical(api);
        if (String.isBlank(csv)) throw new ConfigurationException('Specify fields on ' + api);
        Set<String> changes = new Set<String>();
        for (String part : csv.split(',')) {
            Schema.SObjectField f = EchoDescribe.fieldFor(objectName, part.trim());
            if (f == null) throw new ConfigurationException('Unknown field ' + api + '.' + part);
            for (String op : operations) changes.add(token(op, objectName, f.getDescribe().getName()));
        }
        if (removeGrant) {
            grants.removeAll(changes);
            denied.addAll(changes);
        } else {
            denied.removeAll(changes);
            grants.addAll(changes);
        }
        return this;
    }
    public EchoPersona allowFields(String api, String csv) {
        return fieldsFor(api,csv,new Set<String>{'READ','INSERT','UPDATE'},false);
    }
    public EchoPersona allowReadFields(String api, String csv) {
        return fieldsFor(api,csv,new Set<String>{'READ'},false);
    }
    public EchoPersona allowCreateFields(String api, String csv) {
        return fieldsFor(api,csv,new Set<String>{'INSERT'},false);
    }
    public EchoPersona allowUpdateFields(String api, String csv) {
        return fieldsFor(api,csv,new Set<String>{'UPDATE'},false);
    }
    public EchoPersona denyFields(String api, String csv) {
        return fieldsFor(api,csv,new Set<String>{'READ','INSERT','UPDATE'},true);
    }
    private static String customKey(String api) {
        if (String.isBlank(api)) throw new ConfigurationException('Specify a custom permission.');
        return 'CUSTOM/' + api.trim();
    }
    public EchoPersona grantPermission(String api) {
        String key = customKey(api);
        denied.remove(key);
        grants.add(key);
        return this;
    }
    public EchoPersona revokePermission(String api) {
        String key = customKey(api);
        grants.remove(key);
        denied.add(key);
        return this;
    }
    public Boolean hasPermission(String api) { return includesGrant(customKey(api)); }
    public Boolean allows(String op,String api,String field) {
        return includesGrant(token(op,api,null)) &&
            (field == null || field == 'Id' || includesGrant(token(op,api,field)));
    }
    public void requireAccess(String op,String api,String field) {
        if (!allows(op,api,field)) {
            throw new AccessDeniedException(label + ' denied ' + op + ' on ' + api +
                (field == null ? '' : '.' + field));
        }
    }

    private static String setName(String api) {
        if (String.isBlank(api)) throw new ConfigurationException('Specify a permission set API name.');
        return api.trim();
    }
    public static EchoPersona fromPermissionSets(String personaName,Set<String> names) {
        return named(personaName).grantPermissionSets(names);
    }
    public EchoPersona grantPermissionSet(String api) {
        return grantPermissionSets(new Set<String>{api});
    }
    public EchoPersona revokePermissionSet(String api) {
        sources.remove(setName(api));
        return this;
    }

    // Bulk-read only new sets. Publish after all lookups succeed.
    public EchoPersona grantPermissionSets(Set<String> names) {
        if (names == null || names.isEmpty())
            throw new ConfigurationException('Supply permission set names.');
        Set<String> missing = new Set<String>();
        for (String api : names) missing.add(setName(api));
        missing.removeAll(sources.keySet());
        if (missing.isEmpty()) return this;
        if (EchoStore.current().source() != null)
            throw new ConfigurationException('Load new permission sets before starting Echo.');

        Map<Id,String> byId = new Map<Id,String>();
        Map<Id,Set<String>> pending = new Map<Id,Set<String>>();
        for (PermissionSet ps : [SELECT Id,Name FROM PermissionSet WHERE Name IN :missing
                AND IsOwnedByProfile = false AND NamespacePrefix = null AND Type = 'Regular']) {
            byId.put(ps.Id,ps.Name);
            pending.put(ps.Id,new Set<String>());
        }
        missing.removeAll(byId.values());
        if (!missing.isEmpty()) throw new ConfigurationException('Unknown local permission sets ' + missing);
        Set<Id> ids = byId.keySet();
        for (ObjectPermissions obj : [SELECT ParentId,SobjectType,PermissionsRead,PermissionsCreate,
                PermissionsEdit,PermissionsDelete FROM ObjectPermissions WHERE ParentId IN :ids]) {
            Set<String> contribution = pending.get(obj.ParentId);
            if (obj.PermissionsRead) contribution.add(token('READ',obj.SobjectType,null));
            if (obj.PermissionsCreate) contribution.add(token('INSERT',obj.SobjectType,null));
            if (obj.PermissionsEdit) contribution.add(token('UPDATE',obj.SobjectType,null));
            if (obj.PermissionsDelete) contribution.add(token('DELETE',obj.SobjectType,null));
        }
        for (FieldPermissions f : [SELECT ParentId,SobjectType,Field,PermissionsRead,PermissionsEdit
                FROM FieldPermissions WHERE ParentId IN :ids]) {
            Set<String> contribution = pending.get(f.ParentId);
            String col = f.Field.substringAfter('.');
            if (f.PermissionsRead) contribution.add(token('READ',f.SobjectType,col));
            if (f.PermissionsEdit) {
                contribution.add(token('INSERT',f.SobjectType,col));
                contribution.add(token('UPDATE',f.SobjectType,col));
            }
        }
        Map<Id,Set<Id>> parents = new Map<Id,Set<Id>>();
        for (SetupEntityAccess link : [SELECT ParentId,SetupEntityId FROM SetupEntityAccess
                WHERE ParentId IN :ids AND SetupEntityType = 'CustomPermission']) {
            if (!parents.containsKey(link.SetupEntityId)) parents.put(link.SetupEntityId,new Set<Id>());
            parents.get(link.SetupEntityId).add(link.ParentId);
        }
        if (!parents.isEmpty()) {
            Set<Id> customIds = parents.keySet();
            for (CustomPermission cp : [SELECT Id,DeveloperName,NamespacePrefix FROM CustomPermission WHERE Id IN :customIds]) {
                String api = (cp.NamespacePrefix == null ? '' : cp.NamespacePrefix+'__') + cp.DeveloperName;
                for (Id parentId : parents.get(cp.Id)) pending.get(parentId).add(customKey(api));
            }
        }
        for (Id key : ids) sources.put(byId.get(key),pending.get(key));
        return this;
    }
}
