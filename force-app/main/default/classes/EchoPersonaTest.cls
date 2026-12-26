@IsTest
private class EchoPersonaTest {
    private static Echo session() {
        Echo db = Echo.start();
        EchoEngine.routes = new Map<String,List<EchoAction__mdt>>();
        return db;
    }
    private static EchoPersona reader() {
        return EchoPersona.named('Assistant').allowRead('Account').allowReadFields('Account','Name');
    }
    private static IEchoSelector byId(Id key,String fields) {
        return EchoSelector.of('Account').over(fields).filter('Id = :key')
            .bindParams(new Map<String,Object>{'key'=>key});
    }
    private static void denied(IEchoSelector q,String expected) {
        try {
            q.executeQuery();
            Assert.fail('Unexpected access to '+expected);
        } catch (EchoPersona.AccessDeniedException ex) {
            Assert.isTrue(ex.getMessage().contains(expected),ex.getMessage());
        }
    }
    @IsTest static void sameLabelWarmCacheAndCleanup() {
        Echo db = session();
        try {
            Account a = new Account(Name='Demo',Phone='123');
            db.insertRecords(new List<Account>{a});
            EchoPersona rights = reader().allowReadFields('Account','Phone');
            db.asPersona(rights);
            IEchoSelector rich = byId(a.Id,'Id,Name,Phone');
            EchoCache.resetStats();
            rich.executeQuery();
            rich.executeQuery();
            Assert.areEqual(1,EchoCache.stats().hits);
            rights.denyFields('Account','Phone');
            rich.executeQuery(); // installed snapshot stays stable
            db.asPersona(rights);
            Assert.areEqual(0,EchoCache.stats().cachedRecords);
            denied(rich,'Account.Phone');
            byId(a.Id,'Id,Name').executeQuery();
            Assert.areEqual('123',((List<Account>)rich.systemMode().executeQuery())[0].Phone);
            rich.executeQuery();
            Assert.areEqual(1,EchoCache.stats().systemHits);
            denied(rich.userMode(),'Account.Phone');
            db.clearPersona();
            Assert.areEqual('123',((List<Account>)rich.executeQuery())[0].Phone);
            db.asPersona(EchoPersona.named('No grants'));
            denied(rich,'Account');
        } finally { db.stop(); }
        Assert.isFalse(EchoStore.simulating());
        Echo fresh = session();
        try { Assert.areEqual(0,((List<Account>)EchoSelector.of('Account').over('Id,Phone').executeQuery()).size()); }
        finally { fresh.stop(); }
    }

    @IsTest static void filterSortAndParentChecks() {
        Echo db = session();
        try {
            Account a = new Account(Name='Demo',Phone='123');
            db.insertRecords(new List<Account>{a});
            db.insertRecords(new List<Contact>{new Contact(LastName='Test',AccountId=a.Id)});
            EchoPersona p = reader().allowRead('Contact').allowFields('Contact','AccountId');
            db.asPersona(p);
            denied(EchoSelector.of('Account').over('Name').filter('Phone = :p')
                .bindParams(new Map<String,Object>{'p'=>'123'}).withoutCache(),'Account.Phone');
            denied(EchoSelector.of('Contact').over('Id,Account.Phone'),'Account.Phone');
            List<Contact> rows = (List<Contact>)EchoSelector.of('Contact').over('Id,Account.Name').executeQuery();
            Assert.areEqual('Demo',rows[0].Account.Name);
            db.asPersona(p.copy().denyFields('Account','Name'));
            denied(EchoSelector.of('Account').over('Id').orderBy('Name'),'Account.Name');
            denied(EchoSelector.of('Account').over('Name').setLimit(1),'Account.Name');
            try {
                EchoSelector.of('Account').executeQuery();
                Assert.fail('Implicit all-fields read');
            } catch (Echo.MemoryException ex) { Assert.isTrue(ex.getMessage().contains('over()')); }
        } finally { db.stop(); }
    }

    @IsTest static void crudAndAtomicBatch() {
        Echo db = session();
        try {
            EchoPersona p = reader().allowCreate('Account').allowCreateFields('Account','Name')
                .allowUpdate('Account').allowUpdateFields('Account','Phone');
            db.asPersona(p);
            List<Account> rows = new List<Account>();
            for (Integer i=0;i<201;i++) rows.add(new Account(Name='A'+i));
            rows[200].Phone='123';
            try {
                db.insertRecords(rows);
                Assert.fail('Denied field in second chunk');
            } catch (EchoPersona.AccessDeniedException ex) { Assert.isTrue(ex.getMessage().contains('Account.Phone')); }
            Assert.isNull(rows[0].Id);
            Assert.areEqual(0,db.count(Account.SObjectType));
            Account a = new Account(Name='A');
            EchoStore.userMode().insertRecords(new List<Account>{a});
            db.updateRecords(new List<Account>{new Account(Id=a.Id,Phone='456')});
            try {
                db.updateRecords(new List<Account>{new Account(Id=a.Id,Name='B')});
                Assert.fail('Name is read-only on update');
            } catch (EchoPersona.AccessDeniedException ex) { Assert.isTrue(ex.getMessage().contains('UPDATE')); }
            Assert.areEqual('A',db.findById(a.Id).get('Name'));
            Assert.areEqual('456',db.findById(a.Id).get('Phone'));
            try {
                db.deleteRecords(new List<Account>{a});
                Assert.fail('Missing delete');
            } catch (EchoPersona.AccessDeniedException ex) { Assert.isTrue(ex.getMessage().contains('DELETE')); }
            db.asPersona(p.copy().allowDelete('Account'));
            db.deleteRecords(new List<Account>{a});
            Assert.areEqual(0,db.count(Account.SObjectType));
        } finally { db.stop(); }
    }

    private static void blockedGet(EchoGetRecords.Request r,String reason) {
        try {
            EchoGetRecords.run(new List<EchoGetRecords.Request>{r});
            Assert.fail('Expected '+reason);
        } catch (EchoEngine.ConfigurationException ex) {
            Assert.isTrue(ex.getMessage().contains(reason),ex.getMessage());
        }
    }
    @IsTest static void flowModesAndCustomPermissions() {
        Echo db = session();
        try {
            db.asPersona(reader());
            EchoCreateRecords.Request c = new EchoCreateRecords.Request();
            c.records = new List<Account>{new Account(Name='Demo',Phone='123')};
            try {
                EchoCreateRecords.run(new List<EchoCreateRecords.Request>{c});
                Assert.fail('Missing create');
            } catch (EchoPersona.AccessDeniedException ex) { Assert.isTrue(ex.getMessage().contains('INSERT')); }
            c.executionMode='SystemModeWithSharing';
            EchoPersona p = reader().grantPermission('Echo_System_With_Sharing');
            db.asPersona(p);
            EchoCreateRecords.run(new List<EchoCreateRecords.Request>{c});
            EchoGetRecords.Request r = new EchoGetRecords.Request();
            r.targetObject='Account'; r.scopeMode='OBJECT'; r.fields='Name';
            r.criteriaJson='{"logic":"AND","conditions":[{"field":"Phone","op":"eq","value":"123"}]}';
            blockedGet(r,'filter field');
            r.criteriaJson=null; r.sortBy='Phone'; r.sorting='ASC';
            blockedGet(r,'sort field');
            r.sortBy=null; r.sorting=null; r.fields='Phone';
            blockedGet(r,'Account.Phone');
            r.executionMode='SystemModeWithSharing';
            Assert.areEqual('123',EchoGetRecords.run(new List<EchoGetRecords.Request>{r})[0].matches[0].get('Phone'));
            r.executionMode='SystemModeWithoutSharing';
            blockedGet(r,'Echo_System_Without_Sharing');
            db.asPersona(p.copy().revokePermission('Echo_System_With_Sharing').grantPermission('Echo_System_Without_Sharing'));
            Assert.areEqual(1,EchoGetRecords.run(new List<EchoGetRecords.Request>{r})[0].matches.size());
            r.executionMode='SystemModeWithSharing';
            blockedGet(r,'Echo_System_With_Sharing');
        } finally { db.stop(); }
    }

    @IsTest static void beforeSaveUsesWritableFields() {
        Echo db = session();
        try {
            List<SObject> rows = new List<Account>{new Account(Name='Before')};
            EchoFlow.active = new EchoContext('INSERT','BEFORE',rows,null);
            EchoPersona p = reader().allowCreate('Account');
            db.asPersona(p);
            List<SObject> changes = new List<Account>{new Account(Name='After')};
            try {
                EchoFlow.applyChanges(changes,'Name');
                Assert.fail('Field was read-only');
            } catch (EchoEngine.ConfigurationException ex) { Assert.isTrue(ex.getMessage().contains('Name')); }
            db.asPersona(p.allowCreateFields('Account','Name'));
            EchoFlow.applyChanges(changes,'Name');
            Assert.areEqual('After',rows[0].get('Name'));
        } finally { EchoFlow.active=null; db.stop(); }
    }

    @IsTest static void validationParentAndBypass() {
        Echo db = session();
        try {
            Account a = new Account(Name='Blocked');
            db.insertRecords(new List<Account>{a});
            EchoEngine.routes.put('Contact:INSERT:VALIDATION',new List<EchoAction__mdt>{
                new EchoAction__mdt(DeveloperName='RestrictedParent',MasterLabel='RestrictedParent',
                    ObjectName__c='Contact',Operation__c='INSERT',Stage__c='VALIDATION',
                    ActionType__c='VALIDATION',ExecutionOrder__c=1,Active__c=true,
                    Formula__c='Account.Name = "Blocked"',ErrorMessage__c='Review required',
                    BypassPermission__c='Demo_Override')
            });
            EchoPersona p=EchoPersona.named('Intake').allowCreate('Contact').allowFields('Contact','LastName,AccountId');
            db.asPersona(p);
            Contact c = new Contact(LastName='Test',AccountId=a.Id);
            try {
                db.insertRecords(new List<Contact>{c});
                Assert.fail('Validation should run');
            } catch (Echo.RejectedException ex) { Assert.isTrue(ex.getMessage().contains('Review required')); }
            denied(byId(a.Id,'Name'),'Account');
            db.asPersona(p.grantPermission('Demo_Override'));
            db.insertRecords(new List<Contact>{new Contact(LastName='Test',AccountId=a.Id)});
            Assert.areEqual(1,db.count(Contact.SObjectType));
        } finally { db.stop(); }
    }

    private class NestedWrite implements IEchoAction {
        public void execute(EchoContext ctx) {
            ctx.store.insertRecords(new List<Contact>{new Contact(LastName='Nested')});
        }
    }
    @IsTest static void systemWriteDoesNotElevateNestedUserWrite() {
        Echo db=session();
        try {
            db.mockAction(Account.SObjectType,'INSERT','AFTER',new NestedWrite());
            db.asPersona(reader());
            try {
                EchoStore.systemMode().insertRecords(new List<Account>{new Account(Name='Parent')});
                Assert.fail('Nested contact creation should fail');
            } catch (EchoPersona.AccessDeniedException ex) { Assert.isTrue(ex.getMessage().contains('Contact')); }
            Assert.areEqual(0,db.count(Account.SObjectType));
            Assert.areEqual(0,db.count(Contact.SObjectType));
        } finally { db.stop(); }
    }

    @IsTest static void loadExplicitGrantsBeforeSession() {
        EchoPersona p=EchoPersona.fromPermissionSets('Operator',new Set<String>{'Echo_System_With_Sharing'});
        Assert.isTrue(p.hasPermission('Echo_System_With_Sharing'));
        Assert.isFalse(p.hasPermission('Echo_System_Without_Sharing'));
        Echo db=session();
        try {
            db.asPersona(p);
            Assert.areEqual('SystemModeWithSharing',EchoActionAccess.resolve('SystemModeWithSharing'));
            try {
                p.grantPermissionSet('Echo_System_Without_Sharing');
                Assert.fail('Setup query during session');
            } catch (EchoPersona.ConfigurationException ex) { Assert.isTrue(ex.getMessage().contains('before')); }
        } finally { db.stop(); }
    }

    @IsTest static void composeAndRevokeSets() {
        EchoPersona advisor = EchoPersona.named('Advisor')
            .grantPermissionSet('Echo_System_With_Sharing')
            .grantPermissionSet('Echo_System_Without_Sharing')
            .grantPermission('Echo_System_With_Sharing');
        Integer baseline = Limits.getQueries();
        EchoPersona assistant = advisor.copy('Assistant')
            .grantPermissionSets(new Set<String>{'Echo_System_With_Sharing','Echo_System_Without_Sharing'})
            .revokePermissionSet('Echo_System_Without_Sharing')
            .revokePermissionSet('Echo_System_With_Sharing');
        Assert.areEqual(baseline,Limits.getQueries());
        Assert.isTrue(assistant.hasPermission('Echo_System_With_Sharing'));
        Assert.isFalse(assistant.hasPermission('Echo_System_Without_Sharing'));
        Assert.isTrue(advisor.hasPermission('Echo_System_Without_Sharing'));
        Assert.areEqual('Advisor',advisor.label);
        Assert.areEqual('Assistant',assistant.label);
        advisor.revokePermission('Echo_System_With_Sharing');
        Assert.isFalse(advisor.hasPermission('Echo_System_With_Sharing'));
        advisor.grantPermission('Echo_System_With_Sharing');
        Assert.isTrue(advisor.hasPermission('Echo_System_With_Sharing'));
    }

    @IsTest static void importsAreAtomic() {
        EchoPersona p = reader();
        try {
            p.grantPermissionSets(new Set<String>{'Echo_System_With_Sharing','Echo_Persona_Missing_390_999'});
            Assert.fail('Unknown permission set');
        } catch (EchoPersona.ConfigurationException ex) {
            Assert.isTrue(ex.getMessage().contains('Echo_Persona_Missing_390_999'));
        }
        Assert.isFalse(p.hasPermission('Echo_System_With_Sharing'));
        Assert.isTrue(p.allows('READ','Account','Name'));
        try {
            p.copy('  ');
            Assert.fail('Empty name');
        } catch (EchoPersona.ConfigurationException ex) {
            Assert.isTrue(ex.getMessage().contains('name'));
        }
    }
}
