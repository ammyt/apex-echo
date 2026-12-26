@IsTest
private class EchoMemoryTest {
    @IsTest static void dynamicFormulaTypes() {
        // Contact has no registry entry. All three use the same formula compiler.
        Assert.isTrue(EchoEngine.testRule('Account', 'Managed_Intake__c',
            new Account(Managed_Intake__c=true)));
        Assert.isTrue(EchoEngine.testRule('Task', 'BEGINS(Subject, "[Intake] ")',
            new Task(Subject='[Intake] Review')));
        Assert.isTrue(EchoEngine.testRule('Contact', 'ISBLANK(LastName)', new Contact()));
        Assert.isFalse(EchoEngine.testRule('Contact', 'ISBLANK(LastName)',
            new Contact(LastName='Example')));
        Assert.areEqual(0, Limits.getDmlStatements());
        Assert.areEqual(0, Limits.getQueries());
    }

    private static Account sample(String rawAccountNumber) {
        return new Account(Name='Acme',AccountNumber=rawAccountNumber,Managed_Intake__c=true);
    }

    @IsTest static void fullProductionServiceInMemory() {
        Echo db = Echo.start();
        try {
            Account a = sample('ac- 42');
            CustomerService.onboard(new List<Account>{a});
            Assert.isNotNull(a.Id);
            Assert.areEqual('AC-42',db.findById(a.Id).get('AccountNumber'));
            List<Task> tasks = CustomerService.tasksFor(new Set<Id>{a.Id});
            Assert.areEqual(2,tasks.size());
            Set<String> subjects = new Set<String>();
            for (Task t : tasks) {
                Assert.areEqual('Account onboarding',t.Description);
                subjects.add(t.Subject);
            }
            Assert.areEqual(new Set<String>{'[Intake] Review AC-42','[Intake] Welcome Acme'},subjects);
            Assert.areEqual(new List<String>{'Clean_Number','Normalize_Number','Validate_Number',
                'Review_Task','Task_Note','Welcome_Task','Task_Note'},db.trace());
            db.assertNoDatabaseAccess();
        } finally { db.stop(); }
    }

    @IsTest static void rejectionIsAtomic() {
        Echo db = Echo.start();
        try {
            List<Account> batch = new List<Account>{sample('ac-1'),sample('oops')};
            try {
                CustomerService.onboard(batch);
                Assert.fail('Expected validation failure');
            } catch (Echo.RejectedException e) {
                Assert.areEqual('Use AC- followed by digits.',e.getMessage());
            }
            Assert.isNull(batch[0].Id);
            Assert.areEqual(0,db.count(Account.SObjectType));
            Assert.areEqual(0,db.count(Task.SObjectType));
            Assert.areEqual(3,db.trace().size());
            db.disable(Echo.ActionType.VALIDATION);
            CustomerService.onboard(batch);
            Assert.areEqual(4,db.count(Task.SObjectType));
        } finally { db.stop(); }
    }

    @IsTest static void onlyAfterFlowsAreSkipped() {
        Echo db = Echo.start();
        try {
            db.disable(Echo.ActionType.FLOW, Echo.Stage.AFTER);
            CustomerService.onboard(new List<Account>{sample('ac- 42')});
            db.expectAction('Clean_Number').executedOnce();
            db.expectAction('Review_Task').executedOnce();
            db.expectAction('Welcome_Task').neverExecuted();
            db.expectAction('Task_Note').executedOnce();
            Assert.areEqual(1, db.count(Task.SObjectType));

            db.resetActions();
            CustomerService.onboard(new List<Account>{sample('ac- 43')});
            db.expectAction('Welcome_Task').executedOnce();
            Assert.areEqual(3, db.count(Task.SObjectType));
        } finally { db.stop(); }
    }

    @IsTest static void switchesAndIsolation() {
        Echo db = Echo.start();
        try {
            db.disableAction('Welcome_Task');
            CustomerService.onboard(new List<Account>{sample('ac-1')});
            Assert.areEqual(1,db.count(Task.SObjectType));
            db.resetActions();
            db.enableOnly(new Set<String>{'Normalize_Number'});
            Account a = sample('a b');
            CustomerService.onboard(new List<Account>{a});
            Assert.areEqual('A B',db.findById(a.Id).get('AccountNumber'));
            db.resetActions();
            db.disable(Echo.Stage.AFTER);
            CustomerService.onboard(new List<Account>{sample('ac-2')});
            Assert.areEqual(1,db.count(Task.SObjectType));
        } finally { db.stop(); }
        Assert.isNull(EchoStore.current().source());
        Echo other = Echo.start();
        try {
            CustomerService.onboard(new List<Account>{sample('ac-3')});
            Assert.areEqual(2,other.count(Task.SObjectType));
        } finally { other.stop(); }
    }

    @IsTest static void nestedFailureRestoresParentAndFirstChild() {
        // Fault injection, scoped to this test. Reject the second child write.
        Echo db = Echo.start();
        try {
            db.insertRecords(new List<Account>{new Account(Name='Unaffected')});
            EchoEngine.routes.put('Task:INSERT:VALIDATION',new List<EchoAction__mdt>{
                new EchoAction__mdt(DeveloperName='RejectWelcome',ObjectName__c='Task',
                    Operation__c='INSERT',Stage__c='VALIDATION',ActionType__c='VALIDATION',
                    ExecutionOrder__c=1,Formula__c='BEGINS(Subject, "[Intake] Welcome")',
                    ErrorMessage__c='Injected failure')
            });
            Account a = sample('ac-42');
            try {
                CustomerService.onboard(new List<Account>{a});
                Assert.fail('Expected nested rejection');
            } catch (Echo.RejectedException e) {
                Assert.areEqual('Injected failure',e.getMessage());
            }
            Assert.isNull(a.Id);
            Assert.isTrue(db.trace().contains('Review_Task'));
            Assert.areEqual(1,db.count(Account.SObjectType));
            Assert.areEqual(0,db.count(Task.SObjectType));
        } finally { db.stop(); }
    }

    @IsTest static void twoHundredAccounts() {
        Echo db = Echo.start();
        try {
            List<Account> batch = new List<Account>();
            for (Integer i=0; i<200; i++) {
                Account a = sample('ac- ' + i);
                a.Name = 'Acme ' + i;
                batch.add(a);
            }
            CustomerService.onboard(batch);
            Assert.areEqual(400,db.count(Task.SObjectType));
            Assert.areEqual(7,db.trace().size());
            Map<Id,Set<String>> byAccount = new Map<Id,Set<String>>();
            for (SObject item : db.allRows(Task.SObjectType)) {
                Task t = (Task)item;
                if (!byAccount.containsKey(t.WhatId)) byAccount.put(t.WhatId,new Set<String>());
                byAccount.get(t.WhatId).add(t.Subject);
            }
            for (Integer i=0; i<200; i++) {
                Assert.areEqual(new Set<String>{'[Intake] Review AC-'+i,'[Intake] Welcome Acme '+i},
                    byAccount.get(batch[i].Id));
            }
        } finally { db.stop(); }
    }

    @IsTest static void flowAdaptersUseTheCurrentStore() {
        Echo db = Echo.start();
        try {
            Account a = new Account(Name='Original');
            EchoWrite.Request w = new EchoWrite.Request();
            w.operation = 'INSERT';
            w.records = new List<SObject>{a};
            EchoWrite.applyWrites(new List<EchoWrite.Request>{w});
            w.operation = 'UPDATE';
            a.Name = 'Updated';
            EchoWrite.applyWrites(new List<EchoWrite.Request>{w});
            EchoRead.Request r = new EchoRead.Request();
            r.records = new List<SObject>{new Account(Id=a.Id)};
            r.fields = 'Id, Name';
            List<EchoRead.Response> responses = EchoRead.readRows(
                new List<EchoRead.Request>{r,r});
            Assert.areEqual(2,responses.size());
            Assert.areEqual('Updated',responses[1].records[0].get('Name'));
            w.operation = 'DELETE';
            EchoWrite.applyWrites(new List<EchoWrite.Request>{w});
            Assert.isNull(db.findById(a.Id));
        } finally { db.stop(); }
    }

    @IsTest static void accountSelectorReturnsOnlyRequestedFields() {
        Echo db = Echo.start();
        try {
            Account a = new Account(Name='Projection test',Phone='123');
            db.insertRecords(new List<Account>{a});

            Account result = (Account)AccountSelector.fetch('Id,Name')
                .filter('Id = :key').bindParams(new Map<String,Object>{'key'=>a.Id})
                .setLimit(1).executeQuery();

            Assert.isNotNull(result);
            Assert.areEqual(a.Id,result.Id);
            Assert.areEqual(a.Name,result.Name);
            Assert.isFalse(result.getPopulatedFieldsAsMap().containsKey('Phone'));
        } finally { db.stop(); }
    }

    @IsTest static void transparentParentLookupAndUnsupportedQueries() {
        Echo db = Echo.start();
        try {
            Account a = new Account(Name='No intake');
            db.insertRecords(new List<Account>{a});
            Assert.areEqual(0,db.trace().size());
            db.insertRecords(new List<Contact>{new Contact(LastName='Test',AccountId=a.Id)});
            Contact child = (Contact)EchoSelector.of('Contact').over('Account.Name')
                .filter('AccountId = :key').bindParams(new Map<String,Object>{'key'=>a.Id})
                .setLimit(1).executeQuery();
            Assert.areEqual(a.Name,child.Account.Name);
            Assert.areEqual(1,((List<Account>)AccountSelector.fetch().executeQuery()).size());
            try {
                EchoSelector.of('Account').filter('Name LIKE :n').executeQuery();
                Assert.fail('Unsupported filter accepted');
            } catch (Echo.MemoryException e) {
                Assert.isTrue(e.getMessage().contains('Unsupported'));
            }
        } finally { db.stop(); }
    }

    @IsTest static void updateDeleteAndOldSnapshots() {
        Echo db = Echo.start();
        try {
            Account a = new Account(Name='Original',Phone='123');
            db.insertRecords(new List<Account>{a});
            Account oldCopy = (Account)db.findById(a.Id);
            db.updateRecords(new List<Account>{new Account(Id=a.Id,Name='Updated')});
            Account updated = (Account)db.findById(a.Id);
            Assert.areEqual('Updated',updated.Name);
            Assert.areEqual('123',updated.Phone);
            Map<Id,SObject> previous = new Map<Id,SObject>{a.Id=>oldCopy};
            EchoContext ctx = new EchoContext('UPDATE','BEFORE',
                new List<SObject>{updated},previous);
            Assert.areEqual('Original',ctx.oldMap.get(a.Id).get('Name'));
            Assert.areEqual('Updated',ctx.newMap.get(a.Id).get('Name'));
            db.deleteRecords(new List<Account>{a});
            Assert.isNull(db.findById(a.Id));
            try {
                db.updateRecords(new List<Account>{updated});
                Assert.fail('Missing ID accepted');
            } catch (Echo.MemoryException e) {
                Assert.isTrue(e.getMessage().contains('Missing'));
            }
        } finally { db.stop(); }
    }

    @IsTest static void mixedEligibilityInOneBatch() {
        Echo db = Echo.start();
        try {
            Account ordinary = new Account(Name='Other',AccountNumber='x');
            Account managed = sample('ac- 5');
            CustomerService.onboard(new List<Account>{ordinary,managed});
            Assert.areEqual('x',db.findById(ordinary.Id).get('AccountNumber'));
            Assert.areEqual('AC-5',db.findById(managed.Id).get('AccountNumber'));
            Assert.areEqual(2,db.count(Task.SObjectType));
            for (SObject item : db.allRows(Task.SObjectType)) Assert.areEqual(managed.Id,item.get('WhatId'));
        } finally { db.stop(); }
    }
  @IsTest
  static void nestedTrace() {
    Echo db = Echo.start();
    try {
      db.enableTracing();
      CustomerService.onboard(new List<Account>{
        new Account(Name = 'Nested', AccountNumber = 'ac- 42', Managed_Intake__c = true)
      });
      db.expectAction('Task_Note').count(2);
      db.expectAction('Review_Task').executedBefore('Welcome_Task');
      Assert.areEqual(2, db.history.peakDepth);
      Assert.areEqual(7, db.history.events.size());
      Assert.areEqual(2, db.history.events[4].depth);
    } finally {
      db.stop();
    }
  }

    @IsTest static void registeredFlowsRunInBulkAndReleaseContext() {
        Echo db=Echo.start();
        try {
            Account a=new Account(Name='First',Managed_Intake__c=true,AccountNumber='ac- 19');
            Account b=new Account(Name='Second',Managed_Intake__c=true,AccountNumber='ac- 20');
            db.insertRecords(new List<Account>{a,b});
            Assert.areEqual('AC-19',db.findById(a.Id).get('AccountNumber'));
            Assert.areEqual('AC-20',db.findById(b.Id).get('AccountNumber'));
            Assert.areEqual(4,db.count(Task.SObjectType));
            Assert.isNull(EchoFlow.active);
        } finally { db.stop(); }
    }
}
