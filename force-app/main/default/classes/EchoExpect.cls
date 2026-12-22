@IsTest
public class EchoExpect {
  private Echo db;
  private Schema.SObjectType kind;
  private String action;
  public EchoExpect(Echo session, Schema.SObjectType token) {
    db = session;
    kind = token;
  }
  public EchoExpect(Echo session, String name) {
    db = session;
    action = name;
  }
  public EchoExpect count(Integer expected) {
    if (kind != null)
      Assert.areEqual(expected, db.count(kind), kind.getDescribe().getName());
    else {
      Integer total = 0;
      for (String name : db.trace())
        if (name.equals(action))
          total++;
      Assert.areEqual(expected, total, 'Executions of ' + action);
    }
    return this;
  }
  public EchoExpect fieldEquals(String field, Object expected) {
    Assert.isNotNull(kind, 'Use expect(SObjectType)');
    count(1);
    Assert.areEqual(expected, db.allRows(kind)[0].get(field), field);
    return this;
  }
  public EchoExpect executedOnce() {
    Assert.isNotNull(action);
    return count(1);
  }
  public EchoExpect neverExecuted() {
    Assert.isNotNull(action);
    return count(0);
  }
  public EchoExpect executedBefore(String other) {
    Assert.isNotNull(action);
    List<String> names = db.trace();
    Integer first = names.indexOf(action);
    Assert.isTrue(first >= 0 && first < names.indexOf(other), action + ' must precede ' + other);
    return this;
  }
}
