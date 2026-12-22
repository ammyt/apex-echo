@IsTest
private class EchoValidationBenchmark {
  private static String expression(String scenario, Integer i) {
    String literal = '"Blocked' + i + '"';
    String direct = 'Name = ' + literal;
    if (scenario == 'direct')
      return direct;
    if (scenario == 'entry')
      return direct;
    if (scenario == 'changed')
      return 'AND(ISCHANGED(Name), ' + direct + ')';
    if (scenario == 'prior')
      return 'PRIORVALUE(Name) = ' + literal;
    if (scenario == 'reject')
      return i == 0 ? 'Name = "Edited 0"' : direct;
    if (scenario == 'mixed')
      return 'AND(ISCHANGED(Name), OR(Parent.Name = ' + literal + ', ' + direct + '))';
    List<String> fields = new List<String>{ 'Parent.Name', 'Parent.Phone', 'Parent.BillingCity' };
    return fields[Math.mod(i, 3)] + ' = ' + literal;
  }
  private static void runCase(String mode, String scenario, String detail) {
    Echo db;
    Boolean memoryMode = mode == 'memory';
    if (memoryMode)
      db = Echo.start();
    try {
      EchoEngine.routes = new Map<String, List<EchoAction__mdt>>();
      IEchoStore provider = EchoStore.current();
      Integer parentCount = scenario == 'distinct' ? 200 : (scenario == 'shared' ? 1 : 10);
      List<Account> parents = new List<Account>(),
        children = new List<Account>(),
        edits = new List<Account>();
      for (Integer i = 0; i < parentCount; i++)
        parents.add(new Account(Name = 'Office ' + i, Phone = '123', BillingCity = 'Berlin'));
      provider.insertRecords(parents);
      for (Integer i = 0; i < 200; i++)
        children.add(new Account(Name = 'Child ' + i, ParentId = parents[Math.mod(i, parentCount)].Id));
      provider.insertRecords(children);
      for (Integer i = 0; i < 200; i++)
        edits.add(new Account(Id = children[i].Id, Name = 'Edited ' + i));
      List<EchoAction__mdt> rules = new List<EchoAction__mdt>();
      Integer total = scenario == 'empty' ? 0 : 25;
      for (Integer i = 0; i < total; i++) {
        String label = 'BenchRule' + i;
        rules.add(
          new EchoAction__mdt(
            DeveloperName = label,
            MasterLabel = label,
            ObjectName__c = 'Account',
            Operation__c = 'UPDATE',
            Stage__c = 'VALIDATION',
            ActionType__c = 'VALIDATION',
            ExecutionOrder__c = i + 1,
            Active__c = true,
            EntryCondition__c = scenario == 'entry' ? 'NOT(ISBLANK(Name))' : null,
            Formula__c = expression(scenario, i),
            ErrorMessage__c = label
          )
        );
      }
      EchoEngine.routes.put('Account:UPDATE:VALIDATION', rules);
      EchoCache.clear();
      Integer traceStart = EchoEngine.trace.size();
      Map<String, Object> metrics = new Map<String, Object>{ 'key' => mode + '_' + scenario + '_' + detail };
      // PROFILE BEGIN
      EchoTrace.Level setting =
        detail == 'profile'
          ? EchoTrace.Level.DETAILED
          : (detail == 'basic'
            ? EchoTrace.Level.BASIC
            : EchoTrace.Level.OFF);
      if (memoryMode)
        db.enableTracing(setting);
      else if (setting != EchoTrace.Level.OFF)
        EchoTrace.start(setting);
      // PROFILE END
      Test.startTest();
      Integer q = Limits.getQueries(),
        d = Limits.getDmlStatements(),
        cpu = Limits.getCpuTime();
      Long started = Datetime.now().getTime();
      Boolean rejected = false;
      try {
        provider.updateRecords(edits);
      } catch (Echo.RejectedException ex) {
        Assert.isTrue(memoryMode && ex.getMessage().contains('BenchRule0'), ex.getMessage());
        rejected = true;
      } catch (DmlException ex) {
        Assert.isTrue(!memoryMode && ex.getMessage().contains('BenchRule0'), ex.getMessage());
        rejected = true;
      }
      metrics.put('cpu', Limits.getCpuTime() - cpu);
      metrics.put('elapsed', Datetime.now().getTime() - started);
      metrics.put('queries', Limits.getQueries() - q);
      metrics.put('dml', Limits.getDmlStatements() - d);
      Test.stopTest();
      Assert.areEqual(scenario == 'reject', rejected);
      Assert.areEqual(total, EchoEngine.trace.size() - traceStart);
      Id first = children[0].Id;
      Account persisted;
      if (memoryMode)
        persisted = (Account) db.findById(first);
      else
        persisted = [SELECT Name FROM Account WHERE Id = :first];
      Assert.areEqual(rejected ? 'Child 0' : 'Edited 0', persisted.Name);
      // PROFILE BEGIN
      if (detail == 'profile') {
        EchoTrace report = EchoTrace.current;
        metrics.put('calls', report.evaluated);
        metrics.put('reused', report.reused);
        metrics.put('entryReuses', report.entryReuses);
        metrics.put('prepare', report.preparationCpu);
        metrics.put('plan', report.planningCpu);
        metrics.put('evaluate', report.evaluationCpu);
        if (scenario == 'parents')
          Assert.areEqual(250, report.evaluated);
        if (scenario == 'entry')
          Assert.areEqual(24, report.entryReuses);
      }
      // PROFILE END
      System.debug(LoggingLevel.ERROR, 'ECHO362 ' + JSON.serialize(metrics));
    } finally {
      if (db != null)
        db.stop();
      // PROFILE BEGIN
      else if (EchoTrace.current != null)
        EchoTrace.current.stop();
      // PROFILE END
    }
  }
  @IsTest
  static void memory_empty_off() {
    runCase('memory', 'empty', 'off');
  }
  @IsTest
  static void memory_empty_profile() {
    runCase('memory', 'empty', 'profile');
  }
  @IsTest
  static void memory_direct_off() {
    runCase('memory', 'direct', 'off');
  }
  @IsTest
  static void memory_direct_profile() {
    runCase('memory', 'direct', 'profile');
  }
  @IsTest
  static void memory_shared_off() {
    runCase('memory', 'shared', 'off');
  }
  @IsTest
  static void memory_shared_profile() {
    runCase('memory', 'shared', 'profile');
  }
  @IsTest
  static void memory_parents_off() {
    runCase('memory', 'parents', 'off');
  }
  @IsTest
  static void memory_parents_basic() {
    runCase('memory', 'parents', 'basic');
  }
  @IsTest
  static void memory_parents_profile() {
    runCase('memory', 'parents', 'profile');
  }
  @IsTest
  static void memory_distinct_off() {
    runCase('memory', 'distinct', 'off');
  }
  @IsTest
  static void memory_distinct_profile() {
    runCase('memory', 'distinct', 'profile');
  }
  @IsTest
  static void memory_entry_off() {
    runCase('memory', 'entry', 'off');
  }
  @IsTest
  static void memory_entry_profile() {
    runCase('memory', 'entry', 'profile');
  }
  @IsTest
  static void memory_mixed_off() {
    runCase('memory', 'mixed', 'off');
  }
  @IsTest
  static void memory_mixed_profile() {
    runCase('memory', 'mixed', 'profile');
  }
  @IsTest
  static void memory_changed_off() {
    runCase('memory', 'changed', 'off');
  }
  @IsTest
  static void memory_changed_profile() {
    runCase('memory', 'changed', 'profile');
  }
  @IsTest
  static void memory_prior_off() {
    runCase('memory', 'prior', 'off');
  }
  @IsTest
  static void memory_prior_profile() {
    runCase('memory', 'prior', 'profile');
  }
  @IsTest
  static void memory_reject_off() {
    runCase('memory', 'reject', 'off');
  }
  @IsTest
  static void memory_reject_profile() {
    runCase('memory', 'reject', 'profile');
  }
  @IsTest
  static void native_empty_off() {
    runCase('native', 'empty', 'off');
  }
  @IsTest
  static void native_empty_profile() {
    runCase('native', 'empty', 'profile');
  }
  @IsTest
  static void native_direct_off() {
    runCase('native', 'direct', 'off');
  }
  @IsTest
  static void native_direct_profile() {
    runCase('native', 'direct', 'profile');
  }
  @IsTest
  static void native_shared_off() {
    runCase('native', 'shared', 'off');
  }
  @IsTest
  static void native_shared_profile() {
    runCase('native', 'shared', 'profile');
  }
  @IsTest
  static void native_parents_off() {
    runCase('native', 'parents', 'off');
  }
  @IsTest
  static void native_parents_basic() {
    runCase('native', 'parents', 'basic');
  }
  @IsTest
  static void native_parents_profile() {
    runCase('native', 'parents', 'profile');
  }
  @IsTest
  static void native_distinct_off() {
    runCase('native', 'distinct', 'off');
  }
  @IsTest
  static void native_distinct_profile() {
    runCase('native', 'distinct', 'profile');
  }
  @IsTest
  static void native_entry_off() {
    runCase('native', 'entry', 'off');
  }
  @IsTest
  static void native_entry_profile() {
    runCase('native', 'entry', 'profile');
  }
  @IsTest
  static void native_mixed_off() {
    runCase('native', 'mixed', 'off');
  }
  @IsTest
  static void native_mixed_profile() {
    runCase('native', 'mixed', 'profile');
  }
  @IsTest
  static void native_changed_off() {
    runCase('native', 'changed', 'off');
  }
  @IsTest
  static void native_changed_profile() {
    runCase('native', 'changed', 'profile');
  }
  @IsTest
  static void native_prior_off() {
    runCase('native', 'prior', 'off');
  }
  @IsTest
  static void native_prior_profile() {
    runCase('native', 'prior', 'profile');
  }
  @IsTest
  static void native_reject_off() {
    runCase('native', 'reject', 'off');
  }
  @IsTest
  static void native_reject_profile() {
    runCase('native', 'reject', 'profile');
  }
}
