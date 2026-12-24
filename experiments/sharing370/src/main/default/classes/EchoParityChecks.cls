@IsTest
public inherited sharing class EchoParityChecks {
    private static Set<Id> readNative(Set<Id> ids,String accessKind) {
        List<Contact> rows;
        if (accessKind=='DEFAULT') rows=[SELECT Id,LastName FROM Contact WHERE Id IN :ids];
        else if (accessKind=='USER') rows=[SELECT Id,LastName FROM Contact WHERE Id IN :ids WITH USER_MODE];
        else rows=[SELECT Id,LastName FROM Contact WHERE Id IN :ids WITH SYSTEM_MODE];
        return new Map<Id,Contact>(rows).keySet();
    }
    private static EchoSelector queryFor(Set<Id> ids,String cols,String accessKind) {
        EchoSelector q=EchoSelector.of('Contact').over(cols);
        if (accessKind=='USER') q.userMode();
        if (accessKind=='SYSTEM') q.systemMode();
        q.filter('Id IN :ids').bindParams(new Map<String,Object>{'ids'=>ids});
        return q;
    }
    // A standard field available to one org may be missing in another.
    public static String hiddenField() {
        Map<String,Schema.SObjectField> fields=Contact.SObjectType.getDescribe().fields.getMap();
        for (String api:new List<String>{'Department','Description','Birthdate','Title','Phone','MobilePhone','Email','AssistantName','Fax'}) {
            Schema.SObjectField token=fields.get(api);
            if (token!=null && !token.getDescribe().isAccessible() && !token.getDescribe().isEncrypted() && token.getDescribe().getLength()<=4000) return token.getDescribe().getName();
        }
        throw new FixtureException('No hidden standard Contact field. Check the lab reader profile.');
    }
    private class FixtureException extends Exception {}
    private static Map<Id,Contact> secrets(Set<Id> ids,String accessKind,Boolean echoPath,String fieldApi) {
        List<Contact> rows;
        String cols='Id,'+fieldApi;
        String soql='SELECT '+cols+' FROM Contact WHERE Id IN :ids';
        try {
            if (echoPath) rows=(List<Contact>)queryFor(ids,cols,accessKind).executeQuery();
            else if (accessKind=='DEFAULT') rows=Database.query(soql);
            else if (accessKind=='USER') rows=Database.query(soql,AccessLevel.USER_MODE);
            else rows=Database.query(soql,AccessLevel.SYSTEM_MODE);
        } catch (QueryException denied) {
            if (accessKind=='SYSTEM') throw denied;
            return null;
        }
        return new Map<Id,Contact>(rows);
    }
    private static String writeOne(String operation,String accessKind,Id otherId,Boolean echoPath) {
        Contact row=new Contact(LastName='EchoParityWrite');
        if (operation!='INSERT') row.Id=otherId;
        try {
            if (echoPath) {
                IEchoStore db=EchoStore.current();
                if (accessKind=='USER') db=EchoStore.userMode();
                if (accessKind=='SYSTEM') db=EchoStore.systemMode();
                List<Contact> batch=new List<Contact>{row};
                if (operation=='INSERT') db.insertRecords(batch);
                else if (operation=='UPDATE') db.updateRecords(batch);
                else db.deleteRecords(batch);
            } else if (accessKind=='DEFAULT') {
                if (operation=='INSERT') insert row;
                else if (operation=='UPDATE') update row;
                else delete row;
            } else if (accessKind=='USER') {
                if (operation=='INSERT') insert as user row;
                else if (operation=='UPDATE') update as user row;
                else delete as user row;
            } else {
                if (operation=='INSERT') insert as system row;
                else if (operation=='UPDATE') update as system row;
                else delete as system row;
            }
        } catch (System.TypeException denied) {
            // API 67 can reject the operation before Salesforce produces a DML row error.
            if (accessKind=='SYSTEM' || !denied.getMessage().contains('DML operation '+operation+' not allowed on Contact')) throw denied;
            return 'TYPE_DENIED_'+operation;
        } catch (DmlException denied) {
            return String.valueOf(denied.getDmlStatusCode(0));
        }
        Assert.isNotNull(row.Id);
        return 'OK';
    }
    public static void verify(Id otherId,Set<Id> ids,Boolean broad) {
        String fieldApi=hiddenField();
        Set<Id> own=ids.clone();
        own.remove(otherId);
        for (String accessKind:new List<String>{'DEFAULT','USER','SYSTEM'}) {
            Set<Id> expected=readNative(ids,accessKind);
            Assert.areEqual((broad && accessKind=='SYSTEM') ? ids : own,expected,'Native fixture '+accessKind);
            EchoSelector q=queryFor(ids,'Id,LastName',accessKind);
            List<Contact> rows=(List<Contact>)q.executeQuery();
            Assert.areEqual(expected,new Map<Id,Contact>(rows).keySet(),'Record IDs '+accessKind);
            Map<Id,Contact> nativeSecrets=secrets(ids,accessKind,false,fieldApi);
            if (accessKind=='SYSTEM') Assert.areEqual(expected,nativeSecrets.keySet());
            else Assert.isNull(nativeSecrets,'Expected denied FLS');
            Assert.areEqual(nativeSecrets,secrets(ids,accessKind,true,fieldApi),'Field access '+accessKind);
            // Undo each successful mutation so both paths start with identical rows.
            Savepoint sp=Database.setSavepoint();
            for (String operation:new List<String>{'INSERT','UPDATE','DELETE'}) {
                String nativeStatus=writeOne(operation,accessKind,otherId,false);
                Database.rollback(sp);
                String echoStatus=writeOne(operation,accessKind,otherId,true);
                Database.rollback(sp);
                if (accessKind!='SYSTEM') Assert.areNotEqual('OK',nativeStatus,'Fixture requires read-only user');
                else if (broad || operation=='INSERT') Assert.areEqual('OK',nativeStatus,'Check system baseline');
                Assert.areEqual(nativeStatus,echoStatus,accessKind+' '+operation);
            }
            Database.releaseSavepoint(sp);
        }
    }
}
