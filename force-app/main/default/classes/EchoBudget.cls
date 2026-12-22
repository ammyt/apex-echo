@IsTest
public class EchoBudget {
  public class ExceededException extends Exception {}
  private EchoTrace history;
  private Integer queries, statements, cpu, reads;
  private Map<String, Integer> caps = new Map<String, Integer>();
  public EchoBudget(EchoTrace recorder) {
    history = recorder;
    queries = Limits.getQueries();
    statements = Limits.getDmlStatements();
    reads = history.logicalReads;
    cpu = Limits.getCpuTime();
  }
  private EchoBudget cap(String label, Integer value) {
    Assert.isTrue(value != null && value >= 0, 'Invalid ' + label + ' budget');
    caps.put(label, value);
    return this;
  }
  public EchoBudget maxCpu(Integer value) {
    return cap('CPU ms', value);
  }
  public EchoBudget maxDepth(Integer value) {
    return cap('Depth', value);
  }
  public EchoBudget maxDml(Integer value) {
    return cap('DML', value);
  }
  public EchoBudget maxQueries(Integer value) {
    return cap('SOQL', value);
  }
  public EchoBudget maxLogicalReads(Integer value) {
    return cap('Selector reads', value);
  }
  public void verify() {
    Integer usedCpu = Limits.getCpuTime() - cpu;
    Integer usedQueries = Limits.getQueries() - queries,
      usedDml = Limits.getDmlStatements() - statements;
    Assert.isTrue(
      history === EchoTrace.current && usedCpu >= 0 && usedQueries >= 0 && usedDml >= 0,
      'Keep budget within one limits scope'
    );
    Map<String, Integer> actual = new Map<String, Integer>{
      'CPU ms' => usedCpu,
      'SOQL' => usedQueries,
      'DML' => usedDml,
      'Depth' => history.peakDepth,
      'Selector reads' => history.logicalReads - reads
    };
    for (String label : caps.keySet())
      if (actual.get(label) > caps.get(label))
        throw new ExceededException(
          label + ' budget exceeded. Allowed ' + caps.get(label) + ', used ' + actual.get(label)
        );
  }
}
