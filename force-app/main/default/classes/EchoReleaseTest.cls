@IsTest
private class EchoReleaseTest {
  private class PackageAction implements IEchoAction {
    public void execute(EchoContext ctx) {
      for (SObject row : ctx.rows)
        row.put('Description', 'mocked');
    }
  }
  private class Reject implements IEchoAction {
    public void execute(EchoContext ctx) {
      ctx.rows[0].addError('mock error');
    }
  }
  @IsTest
  static void typedSwitchScope() {
    Echo db = Echo.start();
    try {
      EchoEngine.routes = new Map<String, List<EchoAction__mdt>>{
        'Account:INSERT:VALIDATION' => new List<EchoAction__mdt>{rule('CheckName', 'Name = "X"', null)}
      };
      try {
        db.disable(Echo.ActionType.FLOW, Echo.Stage.VALIDATION);
        Assert.fail('Invalid pair accepted');
      } catch (Echo.MemoryException expected) {
        Assert.isTrue(expected.getMessage().contains('FLOW / VALIDATION'));
      }
      db.disable(Echo.ActionType.VALIDATION, Echo.Stage.VALIDATION);
      db.enableOnly(new Set<String>{'CheckName'});
      db.insertRecords(new List<Account>{new Account(Name='X')});
      db.expectAction('CheckName').neverExecuted();
    } finally { db.stop(); }

    Echo nextSession = Echo.start();
    try {
      Assert.isTrue(EchoEngine.disabledPairs.isEmpty());
      nextSession.disable(Echo.Stage.BEFORE);
      nextSession.mockAction(Account.SObjectType, 'INSERT', 'BEFORE', new Reject());
      nextSession.insertRecords(new List<Account>{new Account(Name='Y')});
      nextSession.expectAction('mock:Account:INSERT:BEFORE:1').neverExecuted();
    } finally { nextSession.stop(); }
  }
  @IsTest
  static void simulatedPackage() {
    Echo db = Echo.start();
    try {
      db.enableTracing();
      db.budget().maxCpu(10000).maxDepth(1).maxQueries(0).maxDml(0).maxLogicalReads(0);
      db.mockBeforeInsert(Account.SObjectType, new PackageAction());
      db.whenInserted(Account.SObjectType).setField('Phone', '123');
      db.insertRecords(new List<Account>{ new Account(Name = 'Test') });
      db.expect(Account.SObjectType)
        .count(1)
        .fieldEquals('Description', 'mocked')
        .fieldEquals('Phone', '123');
      db.expectAction('mock:Account:INSERT:BEFORE:1')
        .executedOnce()
        .executedBefore('mock:Account:INSERT:BEFORE:2');
      db.expectAction('Unregistered_Action').neverExecuted();
      Assert.isTrue(db.history.events[0].changes.contains('0.Description'));
      Assert.isTrue(db.history.summary().contains('BEFORE'));
      db.assertWithinBudget();
    } finally {
      db.stop();
    }
    db = Echo.start();
    try {
      db.enableTracing(EchoTrace.Level.OFF);
      db.insertRecords(new List<Account>{ new Account(Name = 'Next') });
      db.expect(Account.SObjectType).fieldEquals('Phone', null);
      Assert.areEqual(0, db.history.events.size());
      db.expectAction('mock:Account:INSERT:BEFORE:1').neverExecuted();
    } finally {
      db.stop();
    }
  }
  @IsTest
  static void rollbackAndBudget() {
    Echo db = Echo.start();
    try {
      db.budget().maxDepth(0);
      db.mockAction(Account.SObjectType, 'INSERT', 'AFTER', new Reject());
      Account draft = new Account(Name = 'A');
      try {
        db.insertRecords(new List<Account>{ draft });
        Assert.fail('Should reject');
      } catch (Echo.RejectedException ex) {
        Assert.isTrue(ex.getMessage().contains('mock error'));
      }
      Assert.isNull(draft.Id);
      db.expect(Account.SObjectType).count(0);
      Boolean caught = false;
      try {
        db.assertWithinBudget();
      } catch (EchoBudget.ExceededException ex) {
        caught = ex.getMessage().contains('Depth budget');
      }
      Assert.isTrue(caught);
    } finally {
      db.stop();
    }
  }
  private static EchoAction__mdt rule(String label, String formula, String entry) {
    return new EchoAction__mdt(
      DeveloperName = label,
      MasterLabel = label,
      ObjectName__c = 'Account',
      Operation__c = 'INSERT',
      Stage__c = 'VALIDATION',
      ActionType__c = 'VALIDATION',
      ExecutionOrder__c = 1,
      Formula__c = formula,
      EntryCondition__c = entry,
      ErrorMessage__c = label,
      Active__c = true
    );
  }
  @IsTest
  static void batchReuse() {
    Echo db = Echo.start();
    try {
      EchoEngine.routes = new Map<String, List<EchoAction__mdt>>();
      db.enableTracing();
      Account parent = new Account(Name = 'Bad'),
        other = new Account(Name = 'Good');
      db.insertRecords(new List<Account>{ parent, other });
      String condition = 'Name = "X"';
      EchoEngine.routes.put('Account:INSERT:VALIDATION', new List<EchoAction__mdt>{
        rule('ParentCheck', 'Parent.Name = "Bad"', null),
        rule('Mixed', 'AND(Parent.Name = "Bad", Name = "X")', null),
        rule('GateA', 'Name = "X"', condition),
        rule('GateB', 'Name = "Y"', condition)
      });
      for (Boolean caching : new List<Boolean>{ true, false }) {
        EchoCache.setEnabled(caching);
        List<Account> rows = new List<Account>{
          new Account(Name = 'X', ParentId = parent.Id),
          new Account(Name = 'Y', ParentId = parent.Id),
          new Account(Name = 'X', ParentId = other.Id),
          new Account(Name = 'Y')
        };
        EchoEngine.dispatch('INSERT', 'VALIDATION', rows, null);
        String mode = 'cache=' + String.valueOf(caching);
        Integer startAt = caching ? 0 : 4;
        Assert.areEqual(startAt + 4, db.history.events.size(), mode);
        List<Integer> expected = new List<Integer>{2, 1, 2, 0};
        for (Integer i = 0; i < expected.size(); i++) {
          EchoTrace.Event item = db.history.events[startAt + i];
          Assert.areEqual(expected[i], item.rejections, mode + ' ' + item.action);
        }
        Assert.areEqual(1, rows[0].getErrors().size(), mode);
        Assert.areEqual('ParentCheck | Mixed | GateA', rows[0].getErrors()[0].getMessage(), mode);
        Assert.areEqual('ParentCheck', rows[1].getErrors()[0].getMessage());
        Assert.areEqual(1, rows[1].getErrors().size());
        Assert.areEqual('GateA', rows[2].getErrors()[0].getMessage());
        Assert.areEqual(1, rows[2].getErrors().size());
        Assert.isFalse(rows[3].hasErrors());
      }
      Assert.areEqual(1, db.history.reused);
      Assert.areEqual(1, db.history.entryReuses);
      Assert.areEqual(2, db.history.events[0].rejections);
      Assert.areEqual('REJECTED', db.history.events[0].outcome);
      Assert.isTrue(db.history.logicalReads > 0);
      Assert.isFalse(EchoFormula.plan('Account', 'INSERT', 'TODAY() = TODAY()').stableEntry);
    } finally {
      db.stop();
    }
  }
  @IsTest
  static void groupedFieldErrors() {
    Echo db = Echo.start();
    try {
      EchoAction__mdt first = rule('One', 'Name = "X"', null);
      EchoAction__mdt second = rule('Two', 'Name = "X"', 'Name = "X"');
      first.ErrorField__c = 'Name';
      second.ErrorField__c = 'Name';
      EchoEngine.routes = new Map<String, List<EchoAction__mdt>>{
        'Account:INSERT:VALIDATION' => new List<EchoAction__mdt>{first, second}
      };
      List<Account> batch = new List<Account>{
        new Account(Name='Y'), new Account(Name='X'), new Account(Name='X')
      };
      EchoEngine.dispatch('INSERT', 'VALIDATION', batch, null);
      Assert.isFalse(batch[0].hasErrors());
      for (Integer i = 1; i < batch.size(); i++) {
        Assert.areEqual(1, batch[i].getErrors().size());
        Database.Error problem = batch[i].getErrors()[0];
        Assert.areEqual('One | Two', problem.getMessage());
        Assert.isTrue(problem.getFields().contains('Name'));
      }
    } finally {
      db.stop();
    }
  }

  @IsTest
  static void selectorBudget() {
    Echo db = Echo.start();
    try {
      db.budget().maxLogicalReads(0);
      EchoSelector.of('Account').over('Id,Name').executeQuery();
      Boolean caught = false;
      try {
        db.assertWithinBudget();
      } catch (EchoBudget.ExceededException e) {
        caught = e.getMessage().contains('Selector reads');
      }
      Assert.isTrue(caught);
      db.budget().maxLogicalReads(1);
      db.assertWithinBudget();
    } finally {
      db.stop();
    }
  }
}
