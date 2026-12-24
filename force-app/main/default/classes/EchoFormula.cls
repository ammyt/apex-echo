public inherited sharing class EchoFormula {
  private static final String QUOTED = '"(?:\\\\.|[^"\\\\])*"';
  private static final String IDENT = '[A-Za-z][A-Za-z0-9_]*';
  // Match strings first so that tokens in quoted text are never rewritten.
  private static final Pattern TOKENS = Pattern.compile(
    '(?i)' +
      QUOTED +
      '|\\$[a-z][a-z0-9_]*(?:\\.' +
      IDENT +
      ')*' +
      '|\\bISNEW\\s*\\(\\s*\\)' +
      '|\\bISCHANGED\\s*\\(\\s*(' +
      IDENT +
      ')\\s*\\)' +
      '|\\bPRIORVALUE\\s*\\(\\s*(' +
      IDENT +
      ')\\s*\\)\\s*((?:<>|!=|<=|>=|=|<|>)\\s*(?:' +
      QUOTED +
      '|-?[0-9]+(?:\\.[0-9]+)?|TRUE|FALSE))(?=\\s*(?:$|[,)]|&&|\\|\\|))' +
      '|\\b(?:ISNEW|ISCHANGED|PRIORVALUE)\\s*\\(' +
      '|\\b' +
      IDENT +
      '(?:\\.' +
      IDENT +
      ')+'
  );
  private static Map<String, EchoFormula> plans = new Map<String, EchoFormula>();
  private static final Pattern SIMPLE_PARENT = Pattern.compile(
    '(?i)^\\s*(' +
      IDENT +
      ')\\.' +
      IDENT +
      '\\s*(?:<>|!=|<=|>=|=|<|>)\\s*(?:' +
      QUOTED +
      '|-?[0-9]+(?:\\.[0-9]+)?|TRUE|FALSE)\\s*$'
  );
  private static final Pattern FUNCTION_NAME = Pattern.compile('(?i)(' + IDENT + ')\\s*\\(');
  private static final Set<String> STABLE_FUNCTIONS = new Set<String>{
    'AND',
    'OR',
    'NOT',
    'ISBLANK',
    'ISNULL',
    'ISPICKVAL',
    'ISNEW',
    'ISCHANGED',
    'PRIORVALUE',
    'TEXT'
  };
  public String singleLookup { get; private set; }
  public Boolean stableEntry { get; private set; }
  private FormulaEval.FormulaInstance compiled;
  private Type rowType;
  private String operation;
  private EchoParents parents;
  private Set<String> parentPaths = new Set<String>();
  public void collectParents(EchoParents batch) {
    for (String path : parentPaths)
      batch.addPath(path);
  }
  private List<String> pieces = new List<String>();
  private List<String> testFields = new List<String>();
  private List<FormulaEval.FormulaInstance> oldPredicates = new List<FormulaEval.FormulaInstance>();
  private Map<Integer, FormulaEval.FormulaInstance> variants = new Map<Integer, FormulaEval.FormulaInstance>();

  public static EchoFormula plan(String api, String op, String expression) {
    String key = api + ':' + op + ':' + expression;
    if (!plans.containsKey(key))
      plans.put(key, new EchoFormula(api, op, expression));
    return plans.get(key);
  }
  private FormulaEval.FormulaInstance build(String expr) {
    return System.Formula.builder()
      .withType(rowType)
      .withGlobalVariables(FormulaEval.FormulaGlobal.values())
      .withReturnType(FormulaEval.FormulaReturnType.BOOLEAN)
      .withFormula(expr)
      .build();
  }
  private EchoFormula(String api, String op, String expr) {
    operation = op;
    rowType = System.Type.forName('Schema.' + api);
    if (rowType == null)
      throw new EchoEngine.ConfigurationException('Cannot resolve formula type ' + api);
    Schema.SObjectType token = ((SObject) rowType.newInstance()).getSObjectType();
    parents = new EchoParents(token);
    String unquoted = expr.replaceAll(QUOTED, '');
    if (expr.length() > 255 || unquoted.contains('/*') || unquoted.contains('\'') || unquoted.contains('"')) {
      throw new EchoEngine.ConfigurationException(
        'Use up to 255 characters, double-quoted strings and no comments.'
      );
    }
    if (Pattern.compile('(?:[a-zA-Z_]\\w*\\s+\\.|\\.\\s+[a-zA-Z_])').matcher(unquoted).find()) {
      throw new EchoEngine.ConfigurationException('Remove spaces around relationship dots');
    }
    stableEntry = !unquoted.contains('$');
    Matcher functions = FUNCTION_NAME.matcher(unquoted);
    while (functions.find())
      if (!STABLE_FUNCTIONS.contains(functions.group(1).toUpperCase()))
        stableEntry = false;
    Matcher m = TOKENS.matcher(expr);
    Integer pos = 0;
    String part = '';
    while (m.find()) {
      String word = m.group();
      part += expr.substring(pos, m.start());
      pos = m.end();
      if (word.startsWith('"') || word.startsWith('$')) {
        part += word;
      } else if (m.group(1) != null || m.group(2) != null) {
        String field = m.group(1) == null ? m.group(2) : m.group(1);
        if (EchoDescribe.fieldFor(api,field) == null) {
          throw new EchoEngine.ConfigurationException('Unknown field ' + field);
        }
        if (testFields.size() >= 3)
          throw new EchoEngine.ConfigurationException('At most three change or prior checks per expression');
        if (m.group(2) != null) {
          String prefix = part.trim();
          if (
            prefix.length() > 0 &&
            !prefix.endsWith('(') &&
            !prefix.endsWith(',') &&
            !prefix.endsWith('&&') &&
            !prefix.endsWith('||')
          ) {
            throw new EchoEngine.ConfigurationException('Use PRIORVALUE as a complete comparison');
          }
        }
        pieces.add(part);
        part = '';
        testFields.add(field);
        oldPredicates.add(m.group(2) == null ? null : build(field + ' ' + m.group(3)));
      } else if (word.contains('(')) {
        if (!word.toUpperCase().startsWith('ISNEW') || !word.endsWith(')')) {
          throw new EchoEngine.ConfigurationException(
            'Use ISNEW(), ISCHANGED(Field) or PRIORVALUE(Field) = "text"'
          );
        }
        part += (op == 'INSERT' ? 'TRUE' : 'FALSE');
      } else {
        parents.addPath(word);
        parentPaths.add(word);
        part += word;
      }
    }
    pieces.add(part + expr.substring(pos));
    if (parents.edges() > 5)
      throw new EchoEngine.ConfigurationException('Maximum five distinct parent links per expression');
    String sample = String.join(pieces, '(FALSE)');
    compiled = build(sample);
    variants.put(0, compiled);
    Matcher simple = SIMPLE_PARENT.matcher(expr);
    if (simple.matches() && parentPaths.size() == 1)
      singleLookup = parents.lookupField(simple.group(1));
  }
  public Boolean evaluateSimple(SObject row) {
    if (!testFields.isEmpty())
      throw new EchoEngine.ConfigurationException('Previous values required');
    return (Boolean) compiled.evaluate(row) == true;
  }
  public List<Boolean> evaluateRows(List<SObject> rows, Map<Id, SObject> prior) {
    return evaluateRows(rows, prior, null);
  }
  public List<Boolean> evaluateRows(List<SObject> rows, Map<Id, SObject> prior, EchoParents.Reader loader) {
    return evaluatePrepared(parents.prepare(rows, loader), prior);
  }
  public List<Boolean> evaluatePrepared(List<SObject> rows, Map<Id, SObject> prior) {
    List<Boolean> results = new List<Boolean>();
    if (testFields.isEmpty()) {
      for (SObject row : rows)
        results.add((Boolean) compiled.evaluate(row) == true);
      return results;
    }
    for (SObject item : rows) {
      SObject previous = operation == 'UPDATE' && prior != null ? prior.get(item.Id) : null;
      if (operation == 'UPDATE' && previous == null) {
        throw new EchoEngine.ConfigurationException('Missing previous row on update');
      }
      // Three checks at most. Cache compiled variants only, never per-row outcomes.
      Integer mask = 0;
      Integer bitValue = 1;
      for (Integer i = 0; i < testFields.size(); i++) {
        Boolean flag = false;
        if (oldPredicates[i] != null) {
          flag = (Boolean) oldPredicates[i].evaluate(previous == null ? item : previous);
        } else if (previous != null) {
          Object a = item.get(testFields[i]),
            b = previous.get(testFields[i]);
          flag = a instanceof String && b instanceof String ? !((String) a).equals((String) b) : a != b;
        }
        if (flag == true) mask += bitValue;
        bitValue *= 2;
      }
      FormulaEval.FormulaInstance variant = variants.get(mask);
      if (variant == null) {
        String expr = pieces[0];
        bitValue = 1;
        for (Integer i = 0; i < testFields.size(); i++) {
          expr += ((mask & bitValue) != 0 ? '(TRUE)' : '(FALSE)') + pieces[i + 1];
          bitValue *= 2;
        }
        variant = build(expr);
        variants.put(mask, variant);
      }
      results.add((Boolean) variant.evaluate(item) == true);
    }
    return results;
  }
}
