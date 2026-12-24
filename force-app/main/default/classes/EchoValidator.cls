// Dispatch-local only. Validation never changes values, so eligible rows remain stable.
public inherited sharing class EchoValidator {
  private EchoParents.Reader loader;
  private List<SObject> rows, prepared;
  private Map<Id, SObject> prior;
  private String api, op;
  private Boolean reuse, timed;
  private EchoTrace profile;
  // Keep original positions for unsaved and value-identical records.
  private class Selection {
    List<SObject> items = new List<SObject>();
    List<Integer> positions = new List<Integer>();
  }
  private Selection activeSelection;
  private Map<Integer, Map<String, List<String>>> messages;
  private Map<String, Selection> selectedByEntry = new Map<String, Selection>();
  private Map<String, List<Integer>> groups = new Map<String, List<Integer>>();
  public EchoValidator(
    String objectName,
    String operation,
    List<SObject> inputRows,
    Map<Id, SObject> previous,
    List<EchoAction__mdt> rules
  ) {
    this(objectName, operation, inputRows, previous, rules, null);
  }
  public EchoValidator(
    String objectName,
    String operation,
    List<SObject> inputRows,
    Map<Id, SObject> previous,
    List<EchoAction__mdt> rules,
    EchoParents.Reader parentReader
  ) {
    loader = parentReader;
    rows = inputRows;
    prior = previous;
    api = objectName;
    op = operation;
    profile = EchoTrace.current;
    timed = profile != null && profile.detail == EchoTrace.Level.DETAILED;
    reuse = EchoCache.isEnabled();
    prepared = rows;
    if (!reuse || rules.size() < 2)
      return;
    EchoParents batch = new EchoParents(rows[0].getSObjectType());
    Set<String> seen = new Set<String>();
    for (EchoAction__mdt rule : rules) {
      String expr = String.isBlank(rule.EntryCondition__c) ? rule.Formula__c : rule.EntryCondition__c;
      if (String.isNotBlank(expr) && seen.add(expr)) {
        try {
          EchoFormula.plan(api, op, expr).collectParents(batch);
        } catch (Exception ex) {
          throw new EchoEngine.ConfigurationException(rule.DeveloperName + ' [' + api + ' ' + op + ' VALIDATION] ' + ex.getMessage(), ex);
        }
      }
    }
    // Never prefetch a gated rejection formula for rows that could be skipped.
    if (batch.edges() > 0)
      prepared = batch.prepare(rows, loader);
  }
  public List<SObject> selectEligible(EchoAction__mdt rule) {
    String expr = rule.EntryCondition__c;
    activeSelection = null;
    if (String.isBlank(expr))
      return rows;
    if (selectedByEntry.containsKey(expr)) {
      if (timed)
        profile.entryReuses++;
      activeSelection = selectedByEntry.get(expr);
      return activeSelection.items;
    }
    EchoFormula entry = EchoFormula.plan(api, op, expr);
    List<Boolean> flags = evaluate(entry, rows, true);
    activeSelection = new Selection();
    for (Integer i = 0; i < rows.size(); i++) {
      if (flags[i]) {
        activeSelection.items.add(rows[i]);
        activeSelection.positions.add(i);
      }
    }
    if (reuse && entry.stableEntry)
      selectedByEntry.put(expr, activeSelection);
    return activeSelection.items;
  }
  private List<Boolean> evaluate(EchoFormula plan, List<SObject> selected, Boolean ungated) {
    Integer started = timed ? Limits.getCpuTime() : 0;
    List<Boolean> flags;
    Integer calls = selected.size();
    if (prepared !== rows && ungated) {
      String fk = plan.singleLookup;
      if (fk != null && !groups.containsKey(fk)) {
        Map<Id, Integer> first = new Map<Id, Integer>();
        List<Integer> indexes = new List<Integer>();
        for (Integer i = 0; i < rows.size(); i++) {
          Id key = (Id) rows[i].get(fk);
          if (key != null && !first.containsKey(key))
            first.put(key, i);
          indexes.add(key == null ? i : first.get(key));
        }
        groups.put(fk, indexes);
      }
      if (fk == null)
        flags = plan.evaluatePrepared(prepared, prior);
      else {
        List<Integer> indexes = groups.get(fk);
        flags = new List<Boolean>();
        calls = 0;
        for (Integer i = 0; i < indexes.size(); i++) {
          if (indexes[i] == i) {
            flags.add(plan.evaluateSimple(prepared[i]));
            calls++;
          } else
            flags.add(flags[indexes[i]]);
        }
      }
    } else
      flags = plan.evaluateRows(selected, prior, loader);
    if (timed) {
      profile.evaluationCpu += Limits.getCpuTime() - started;
      profile.evaluated += calls;
      profile.reused += selected.size() - calls;
    }
    return flags;
  }
  public Integer applyRule(EchoAction__mdt rule, List<SObject> selected) {
    EchoFormula plan = EchoFormula.plan(api, op, rule.Formula__c);
    List<Boolean> rejected = evaluate(plan, selected, String.isBlank(rule.EntryCondition__c));
    Integer failures = 0;
    for (Integer i = 0; i < selected.size(); i++) {
      if (!rejected[i])
        continue;
      failures++;
      Integer position = activeSelection == null ? i : activeSelection.positions[i];
      if (messages == null) messages = new Map<Integer, Map<String, List<String>>>();
      if (!messages.containsKey(position)) messages.put(position, new Map<String, List<String>>());
      Map<String, List<String>> targets = messages.get(position);
      String target = String.isBlank(rule.ErrorField__c) ? '' : rule.ErrorField__c;
      if (!targets.containsKey(target)) targets.put(target, new List<String>());
      targets.get(target).add(rule.ErrorMessage__c);
    }
    return failures;
  }

  // Repeated addError calls on one target can overwrite earlier messages.
  // Emit once per row and field, preserving the rule execution order.
  public void publishErrors() {
    if (messages == null) return;
    for (Integer position : messages.keySet()) {
      Map<String, List<String>> targets = messages.get(position);
      for (String target : targets.keySet()) {
        String message = String.join(targets.get(target), ' | ');
        if (target == '') rows[position].addError(message);
        else rows[position].addError(target, message);
      }
    }
    messages = null;
  }
}
