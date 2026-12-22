// One recorder per test scope. No field values leave the transaction.
public class EchoTrace {
  public enum Level {
    OFF,
    BASIC,
    DETAILED
  }
  public class ScopeException extends Exception {}
  public class Event {
    public String action, objectName, operation, stage, outcome;
    public Integer depth,
      records,
      rejections = 0,
      cpu,
      queries,
      dml,
      hits,
      reads;
    public List<String> changes = new List<String>();
    private transient List<Map<String, Object>> originals;
  }
  public static EchoTrace current { get; private set; }
  public Level detail { get; private set; }
  public List<Event> events = new List<Event>();
  public Integer logicalReads = 0,
    peakDepth = 0,
    evaluated = 0,
    reused = 0,
    entryReuses = 0;
  public Integer planningCpu = 0,
    preparationCpu = 0,
    evaluationCpu = 0;
  private Integer openEvents = 0;
  public static EchoTrace start(Level setting) {
    if (!Test.isRunningTest() || current != null || setting == null)
      throw new ScopeException('Expected one test trace');
    current = new EchoTrace();
    current.detail = setting;
    return current;
  }
  public void stop() {
    if (current !== this || openEvents != 0)
      throw new ScopeException('Invalid trace scope');
    current = null;
  }
  public void configure(Level setting) {
    if (current !== this || openEvents != 0 || setting == null)
      throw new ScopeException('Invalid trace level or scope');
    detail = setting;
  }
  public static Event beginAction(String action, String op, String stage, List<SObject> rows, Integer depth) {
    if (current == null || current.detail == Level.OFF)
      return null;
    Event e = new Event();
    e.action = action;
    e.objectName = rows[0].getSObjectType().getDescribe().getName();
    e.operation = op;
    e.stage = stage;
    e.depth = depth;
    e.records = rows.size();
    e.outcome = 'FAILED';
    if (current.detail == Level.DETAILED) {
      if (stage == 'BEFORE' && op != 'DELETE') {
        e.originals = new List<Map<String, Object>>();
        for (SObject row : rows)
          e.originals.add(row.getPopulatedFieldsAsMap().clone());
      }
      e.queries = Limits.getQueries();
      e.dml = Limits.getDmlStatements();
      e.hits = EchoCache.hitCount();
      e.reads = current.logicalReads;
      e.cpu = Limits.getCpuTime();
    }
    current.events.add(e);
    current.openEvents++;
    return e;
  }
  public static void finishAction(Event e, List<SObject> rows, Boolean success) {
    if (e == null)
      return;
    current.openEvents--;
    if (success && e.stage != 'VALIDATION') {
      for (SObject row : rows)
        if (row.hasErrors())
          e.rejections++;
    }
    if (success)
      e.outcome = e.rejections > 0 ? 'REJECTED' : 'OK';
    if (e.cpu == null)
      return;
    e.cpu = Limits.getCpuTime() - e.cpu;
    e.queries = Limits.getQueries() - e.queries;
    e.dml = Limits.getDmlStatements() - e.dml;
    e.hits = EchoCache.hitCount() - e.hits;
    e.reads = current.logicalReads - e.reads;
    if (e.originals == null)
      return;
    for (Integer i = 0; i < Math.min(rows.size(), e.originals.size()); i++) {
      Map<String, Object> fields = rows[i].getPopulatedFieldsAsMap();
      Map<String, Object> original = e.originals[i];
      Set<String> names = original.keySet().clone();
      names.addAll(fields.keySet());
      for (String field : names) {
        Object a = original.get(field),
          b = fields.get(field);
        if (a instanceof String ? !((String) a).equals(b) : a != b)
          e.changes.add(String.valueOf(i) + '.' + field);
      }
    }
    e.originals = null;
  }
  public String summary() {
    return JSON.serialize(this, true);
  }
}
