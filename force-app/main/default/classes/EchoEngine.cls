public inherited sharing class EchoEngine {
  public class ConfigurationException extends Exception {}
  @TestVisible
  private static Map<String, List<EchoAction__mdt>> routes;

  private static Set<String> checked = new Set<String>();
  @TestVisible
  private static Map<String, List<IEchoAction>> mocks;
  private static Integer depth = 0;
  @TestVisible
  private static Set<String> disabledNames = new Set<String>();
  @TestVisible
  private static Set<String> disabledTypes = new Set<String>();
  @TestVisible
  private static Set<String> disabledPairs = new Set<String>();
  @TestVisible
  private static Set<String> disabledPhases = new Set<String>();
  @TestVisible
  private static Set<String> onlyNames;
  @TestVisible
  private static List<String> trace = new List<String>();

  // The reader exists only for a registered native validation dispatch. Never
  // expose it to actions, public formula helpers or the transaction record cache.
  private without sharing class ValidationReader implements EchoParents.Reader {
    private Map<Id,SObject> saved = new Map<Id,SObject>();
    private Map<Id,Set<String>> loaded = new Map<Id,Set<String>>();

    public List<SObject> loadRows(String api, Set<String> columns, Set<Id> ids) {
      Boolean reuse = EchoCache.isEnabled();
      Set<Id> pending = new Set<Id>();
      List<SObject> result = new List<SObject>();
      for (Id key : ids) {
        if (reuse && loaded.containsKey(key) && loaded.get(key).containsAll(columns))
          result.add(saved.get(key).clone(true, false, true, true));
        else
          pending.add(key);
      }
      if (!pending.isEmpty()) {
        String fields = String.join(new List<String>(columns), ',');
        List<SObject> fetched = (List<SObject>) EchoSelector.of(api).over(fields)
          .filter('Id IN :keys').bindParams(new Map<String,Object>{'keys'=>pending})
          .systemMode().withoutCache().executeQuery();
        // attach() mutates relationship fields. Retain only detached, flat rows.
        if (reuse && saved.size() + fetched.size() <= 1000 && columns.size() <= 40 &&
            Limits.getHeapSize() < Limits.getLimitHeapSize() / 2) {
          for (SObject item : fetched) {
            saved.put(item.Id, item.clone(true, false, true, true));
            loaded.put(item.Id, columns);
          }
        }
        result.addAll(fetched);
      }
      return result;
    }
  }

  private class BySequence implements Comparator<EchoAction__mdt> {
    public Integer compare(EchoAction__mdt a, EchoAction__mdt b) {
      if (a.ExecutionOrder__c == b.ExecutionOrder__c) {
        return a.DeveloperName.compareTo(b.DeveloperName);
      }
      return a.ExecutionOrder__c < b.ExecutionOrder__c ? -1 : 1;
    }
  }
  @TestVisible
  private static Boolean testRule(String api, String expression, SObject row) {
    return EchoFormula.plan(api, 'INSERT', expression).evaluateRows(new List<SObject>{ row }, null)[0];
  }
  private static void validateExpression(EchoAction__mdt a, String expression, String prefix) {
    try {
      EchoFormula.plan(a.ObjectName__c, a.Operation__c, expression);
    } catch (Exception ex) {
      throw new ConfigurationException(prefix + ex.getMessage(), ex);
    }
  }
  public static void validateAction(EchoAction__mdt a) {
    String msg = 'Invalid action ' + a.DeveloperName + ' [' + a.ObjectName__c + ' ' + a.Operation__c + ' ' + a.Stage__c + '] / ';
    if (
      String.isBlank(a.ObjectName__c) ||
      a.ExecutionOrder__c == null ||
      !new Set<String>{ 'INSERT', 'UPDATE', 'DELETE', 'UNDELETE' }.contains(a.Operation__c) ||
      !new Set<String>{ 'BEFORE', 'VALIDATION', 'AFTER' }.contains(a.Stage__c) ||
      !new Set<String>{ 'FLOW', 'APEX', 'VALIDATION' }.contains(a.ActionType__c) ||
      (a.Operation__c == 'UNDELETE' && a.Stage__c != 'AFTER') ||
      ((a.ActionType__c == 'VALIDATION') != (a.Stage__c == 'VALIDATION'))
    ) {
      throw new ConfigurationException(msg + 'operation, phase or kind');
    }
    Schema.SObjectType token = EchoDescribe.resolve(a.ObjectName__c);
    if (token == null || !token.getDescribe().getName().equals(a.ObjectName__c)) {
      throw new ConfigurationException(msg + 'Unknown object. Check the API name and namespace.');
    }

    if (!String.isBlank(a.EntryCondition__c))
      validateExpression(a, a.EntryCondition__c, msg + 'Entry condition / ');
    if (a.ActionType__c == 'VALIDATION') {
      if (String.isNotBlank(a.ErrorField__c) && EchoDescribe.fieldFor(a.ObjectName__c, a.ErrorField__c) == null)
        throw new ConfigurationException(msg + 'Unknown error field ' + a.ErrorField__c);
      if (
        String.isBlank(a.ErrorMessage__c) ||
        String.isBlank(a.Formula__c)
      ) {
        throw new ConfigurationException(msg + 'validation formula, error or field');
      }
      validateExpression(a, a.Formula__c, msg + 'Formula / ');
    } else if (a.ActionType__c == 'APEX') {
      if (String.isBlank(a.ApexClass__c) || Type.forName(a.ApexClass__c) == null) {
        throw new ConfigurationException(msg + 'Cannot resolve Apex class ' + a.ApexClass__c);
      }
    } else {
      if (String.isBlank(a.FlowName__c))
        throw new ConfigurationException(msg + 'Flow name');
    }
  }
  private static List<EchoAction__mdt> actions(String api, String op, String phase) {
    if (routes == null) {
      Map<String, List<EchoAction__mdt>> nextRoutes = new Map<String, List<EchoAction__mdt>>();
      for (EchoAction__mdt a : EchoAction__mdt.getAll().values()) {
        if (!a.Active__c)
          continue;
        String key = a.ObjectName__c + ':' + a.Operation__c + ':' + a.Stage__c;
        if (!nextRoutes.containsKey(key))
          nextRoutes.put(key, new List<EchoAction__mdt>());
        nextRoutes.get(key).add(a);
      }
      for (List<EchoAction__mdt> groupRows : nextRoutes.values())
        groupRows.sort(new BySequence());
      routes = nextRoutes;
    }
    List<EchoAction__mdt> result = routes.get(api + ':' + op + ':' + phase);
    return result == null ? new List<EchoAction__mdt>() : result;
  }

  public static void fromTrigger() {
    if (!Trigger.isExecuting || EchoStore.current().source() != null) {
      throw new ConfigurationException('Unexpected native trigger in memory or outside DML');
    }
    String op = Trigger.isInsert
      ? 'INSERT'
      : Trigger.isUpdate
        ? 'UPDATE'
        : Trigger.isDelete
          ? 'DELETE'
          : 'UNDELETE';
    List<SObject> rows = Trigger.isDelete ? Trigger.old : Trigger.new;
    EchoCache.clear();
    try {
      dispatchTriggerRows(op, rows);
    } finally {
      EchoCache.clear();
    }
  }
  private static void dispatchTriggerRows(String op, List<SObject> rows) {
    if (Trigger.isBefore) {
      dispatch(op, 'BEFORE', rows, Trigger.oldMap);
      dispatch(op, 'VALIDATION', rows, Trigger.oldMap);
    } else {
      dispatch(op, 'AFTER', rows, Trigger.oldMap);
    }
  }

  @TestVisible
  private static void dispatch(String op, String phase, List<SObject> rows, Map<Id, SObject> prior) {
    if (rows.isEmpty() || disabledPhases.contains(phase))
      return;
    if (depth >= 12)
      throw new ConfigurationException('Automation depth exceeded at ' + op);
    depth++;
    try {
      String api = rows[0].getSObjectType().getDescribe().getName();
      if (EchoTrace.current != null)
        EchoTrace.current.peakDepth = Math.max(EchoTrace.current.peakDepth, depth);
      if (mocks != null) {
        String key = api + ':' + op + ':' + phase;
        List<IEchoAction> hooks = mocks.get(key);
        if (hooks != null) {
          Integer seq = 0;
          for (IEchoAction handler : hooks) {
            seq++;
            String label = 'mock:' + key + ':' + seq;
            trace.add(label);
            EchoTrace.Event span = EchoTrace.beginAction(label, op, phase, rows, depth);
            Boolean ok = false;
            try {
              handler.execute(new EchoContext(op, phase, rows, prior));
              ok = true;
            } finally {
              EchoTrace.finishAction(span, rows, ok);
            }
          }
        }
      }
      List<EchoAction__mdt> enabledActions = new List<EchoAction__mdt>();
      for (EchoAction__mdt a : actions(api, op, phase)) {
        if (
          disabledNames.contains(a.DeveloperName) ||
          disabledTypes.contains(a.ActionType__c) ||
          (!disabledPairs.isEmpty() && disabledPairs.contains(a.ActionType__c + ':' + phase)) ||
          (onlyNames != null && !onlyNames.contains(a.DeveloperName))
        )
          continue;
        if (
          String.isNotBlank(a.BypassPermission__c) &&
          EchoStore.hasPermission(a.BypassPermission__c)
        )
          continue;
        if (EchoAutomation.isDisabled(a)) {
          System.debug(LoggingLevel.INFO, 'ECHO_BYPASS ' + api + ':' + op + ':' + phase +
            ' ' + a.DeveloperName + ' rows=' + rows.size() + ' depth=' + depth);
          if (EchoTrace.current != null && EchoTrace.current.detail != EchoTrace.Level.OFF) {
            EchoTrace.Event skipped = new EchoTrace.Event();
            skipped.action = a.DeveloperName;
            skipped.objectName = api;
            skipped.operation = op;
            skipped.stage = phase;
            skipped.depth = depth;
            skipped.records = rows.size();
            skipped.outcome = 'BYPASSED';
            EchoTrace.current.events.add(skipped);
          }
          continue;
        }
        enabledActions.add(a);
      }
      if (enabledActions.isEmpty())
        return;
      EchoTrace profile = EchoTrace.current;
      Boolean timed = profile != null && profile.detail == EchoTrace.Level.DETAILED;
      Integer started = timed ? Limits.getCpuTime() : 0;
      EchoValidator validator;
      if (phase == 'VALIDATION') {
        EchoParents.Reader loader;
        if (EchoStore.simulating() || EchoStore.current().source() == null) loader = new ValidationReader();
        validator = new EchoValidator(api, op, rows, prior, enabledActions, loader);
      }
      if (timed)
        profile.preparationCpu += Limits.getCpuTime() - started;
      for (EchoAction__mdt a : enabledActions) {
        if (!checked.contains(a.DeveloperName)) {
          if (timed)
            started = Limits.getCpuTime();
          validateAction(a);
          checked.add(a.DeveloperName);
          if (timed)
            profile.planningCpu += Limits.getCpuTime() - started;
        }
        List<SObject> selected;
        if (validator != null)
          selected = validator.selectEligible(a);
        else {
          selected = new List<SObject>();
          List<Boolean> eligible = String.isBlank(a.EntryCondition__c)
            ? null
            : EchoFormula.plan(api, op, a.EntryCondition__c).evaluateRows(rows, prior);
          for (Integer idx = 0; idx < rows.size(); idx++) {
            if (!rows[idx].hasErrors() && (eligible == null || eligible[idx]))
              selected.add(rows[idx]);
          }
        }
        if (selected.isEmpty())
          continue;
        if (Test.isRunningTest())
          trace.add(a.DeveloperName);
        EchoTrace.Event span = EchoTrace.beginAction(a.DeveloperName, op, phase, selected, depth);
        Boolean ok = false;
        try {
          if (validator != null) {
            Integer failures = validator.applyRule(a, selected);
            if (span != null)
              span.rejections = failures;
          } else {
            EchoContext ctx = new EchoContext(op, phase, selected, prior);
            if (a.ActionType__c == 'APEX') {
              IEchoAction handler = (IEchoAction) Type.forName(a.ApexClass__c).newInstance();
              handler.execute(ctx);
            } else
              EchoFlow.run(a, ctx);
          }
          ok = true;
        } catch (ConfigurationException problem) {
          throw new ConfigurationException(a.DeveloperName + ' [' + api + ' ' + op + ' ' + phase + '] ' + problem.getMessage(), problem);
        } finally {
          EchoTrace.finishAction(span, selected, ok);
        }
      }
      if (validator != null) validator.publishErrors();
    } finally {
      depth--;
    }
  }
}
