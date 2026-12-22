@IsTest
public class EchoMocks implements IEchoAction {
  private Map<String, Object> defaultsByField = new Map<String, Object>();
  public EchoMocks setField(String field, Object value) {
    defaultsByField.put(field, value);
    return this;
  }
  public void execute(EchoContext ctx) {
    for (SObject row : ctx.newRecords)
      for (String field : defaultsByField.keySet())
        row.put(field, defaultsByField.get(field));
  }
}
