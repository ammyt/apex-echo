# Apex Echo · API guide

Install the framework from `force-app`. Examples using CustomerService, Managed Intake or the six named registrations require the [optional demo](../examples/account-intake/README.md).

The project, framework and intake demo use source API 65.0. The optional sharing lab uses API 67.0 to compare Echo with native Apex callers. Use Echo.start() only in Apex tests. Services resolve EchoStore.current() at call time. In the examples below, paste test snippets inside a test method unless the snippet already defines a class.


# Get started

## Your first memory test

Apex Echo lets you use the same service for a Salesforce save and an in-memory test. The service writes through EchoStore.current() and reads through EchoSelector. In a test, Echo.start() switches both to a temporary store until you call stop().

### 1. Install the framework

From the project root, replace my-dev-org with your development org alias. The framework includes the test utilities. This example needs no demo fields, triggers or permission sets.

~~~bash
sf project deploy start -d force-app -o my-dev-org --wait 30
~~~

### 2. Save this Apex test class

The helper method uses the same store call you would put in a service. The test saves an Account, reads it back by ID and checks that neither operation touched the database.

~~~apex
@IsTest
private class FirstEchoTest {
    private static Id createAccount(String accountName) {
        Account a = new Account(Name=accountName);
        EchoStore.current().insertRecords(new List<Account>{a});
        return a.Id;
    }

    @IsTest static void savesInMemory() {
        Echo db = Echo.start();
        try {
            Id key = createAccount('Summit');
            Account saved = (Account)EchoSelector.of('Account')
                .over('Id,Name').filter('Id = :key')
                .bindParams(new Map<String,Object>{'key'=>key})
                .setLimit(1).executeQuery();
            Assert.areEqual('Summit', saved.Name);
            db.assertNoDatabaseAccess();
        } finally {
            db.stop();
        }
    }
}
~~~

### 3. Run the test

After saving the class in your development org, run the command below. Expect a passing assertion for Summit with zero SOQL queries and zero DML statements in the session.

~~~bash
sf apex run test -o my-dev-org --class-names FirstEchoTest --result-format human --wait 10
~~~

### 4. Add automation

Use Echo Registry to register your first action or rule. Echo runs registered steps in memory. For native saves, connect the object trigger to EchoEngine.fromTrigger(). Raw SOQL and DML use Salesforce directly. The optional Account intake demo includes the triggers, actions and Flows used in later examples.

## Memory sessions · Echo

Test-only implementation of IEchoStore. Start one session per scope. The session tracks counted SOQL, DML statements and DML rows against their starting values.

### `static start() → Echo`

Selects an empty store and saves the previous cache setting. Nested sessions throw MemoryException.

A new session starts with zero Accounts.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Assert.areEqual(0, db.count(Account.SObjectType));
} finally { db.stop(); }
```

### `findById(Id) → SObject`

Returns a detached copy or null. Mutating a copy does not update the stored record.

Read a stored snapshot by synthetic ID.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    Account copy = (Account)db.findById(a.Id);
    copy.Name = 'Local change';
    Assert.areEqual('Acme', db.findById(a.Id).get('Name'));
} finally { db.stop(); }
```

### `allRows(Schema.SObjectType) → List<SObject>`

Detached rows for one type. Avoid relying on iteration order.

Fetch detached snapshots by object type.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    List<SObject> accounts = db.allRows(Account.SObjectType);
    Assert.areEqual(1, accounts.size());
    Assert.areEqual(a.Id, accounts[0].Id);
} finally { db.stop(); }
```

### `count(Schema.SObjectType) → Integer`

Current row count for a type.

The two after actions each create one Task.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    Assert.areEqual(2, db.count(Task.SObjectType));
} finally { db.stop(); }
```

### `trace() → List<String>`

Developer names in execution order since start. One entry per selected action batch, including nested calls and failed attempts.

Both Task writes dispatch Task_Note before the Account sequence finishes.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    Assert.areEqual(new List<String>{
        'Clean_Number', 'Normalize_Number', 'Validate_Number',
        'Review_Task', 'Task_Note', 'Welcome_Task', 'Task_Note'
    }, db.trace());
} finally { db.stop(); }
```

### `assertNoDatabaseAccess() → void`

Compares the three limit counters. Keep the scope inside a single governor-limit context.

The selector reads the same store. Unplanned counted SOQL or DML fails the assertion.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    List<Task> tasks = CustomerService.tasksFor(new Set<Id>{a.Id});
    Assert.areEqual(2, tasks.size());
    db.assertNoDatabaseAccess();
} finally { db.stop(); }
```

### `stop() → void`

Restores native routing and the previous cache setting, clears switches and checks the counters. Always call in finally.

The previous provider is active after finally.

**Apex · inside an @IsTest method**

```apex
IEchoStore original = EchoStore.current();
Echo db = Echo.start();
try {
    Assert.isTrue(EchoStore.current() === db);
} finally { db.stop(); }
Assert.isTrue(EchoStore.current() === original);
```

**Apex**

```apex
@IsTest
private class AccountIntakeExampleTest {
    @IsTest static void createsTwoTasks() {
        Echo db = Echo.start();
        try {
            Account a = new Account(Name='Acme',
                AccountNumber='ac- 42', Managed_Intake__c=true);
            CustomerService.onboard(new List<Account>{a});
            Assert.areEqual('AC-42', db.findById(a.Id).get('AccountNumber'));
            Assert.areEqual(2, CustomerService.tasksFor(new Set<Id>{a.Id}).size());
            db.assertNoDatabaseAccess();
        } finally {
            db.stop();
        }
    }
}
```

Writes process batches of up to 200 rows. A failed write restores stored snapshots, including nested writes, and invalidates indexes. The trace remains available. Synthetic IDs only belong to this session. Platform defaults, sharing, required fields and native automation still need native tests.

## Store & writes · EchoStore

Use the current provider for every business write. Native DML defaults to user mode. EchoStore.systemMode() explicitly selects system DML. During a memory session the same methods dispatch registered automation against local snapshots.

### `EchoStore.current()`

Returns the active IEchoStore. Resolve it inside the method so a later test session can replace it.

Retrieve the selected provider. The session itself implements IEchoStore.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    IEchoStore store = EchoStore.current();
    Assert.isTrue(store === db);
} finally { db.stop(); }
```

### `insertRecords(List<SObject>)`

Returns void. Pass new rows of one type without IDs. Read assigned IDs from the input objects. Re-read stored field values after saving.

The store assigns an ID on insert.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    EchoStore.current().insertRecords(new List<Account>{a});
    Assert.isNotNull(a.Id);
} finally { db.stop(); }
```

### `updateRecords(List<SObject>)`

Returns void. Provide an existing ID on every row. Sparse updates merge supplied fields into the stored record in memory.

A sparse update changes the name on the saved copy.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoStore.current().updateRecords(new List<Account>{
        new Account(Id=a.Id, Name='Acme HQ')
    });
    Assert.areEqual('Acme HQ', db.findById(a.Id).get('Name'));
} finally { db.stop(); }
```

### `deleteRecords(List<SObject>)`

Returns void. Supply existing IDs. Delete actions receive the old rows.

The row disappears from the current session.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoStore.current().deleteRecords(new List<Account>{new Account(Id=a.Id)});
    Assert.isNull(db.findById(a.Id));
} finally { db.stop(); }
```

### `source()`

Returns a EchoSelectorSource for memory or null for native queries. No provider methods for upsert, undelete or partial success.

Start outside any session. Only the memory provider supplies a custom source.

**Apex · inside an @IsTest method**

```apex
Assert.isNull(EchoStore.current().source());
Echo db = Echo.start();
try {
    Assert.isNotNull(EchoStore.current().source());
} finally { db.stop(); }
```

**Apex**

```apex
// Inside a test with an active memory session
IEchoStore store = EchoStore.current();
Account a = new Account(Name='North');
store.insertRecords(new List<Account>{a});
store.updateRecords(new List<Account>{
    new Account(Id=a.Id, Name='North HQ')
});
store.deleteRecords(new List<Account>{new Account(Id=a.Id)});
```

Native writes clear the cache before DML and again in a finally block. Let the trigger dispatch the actions. Calling the engine yourself would duplicate that work. A literal insert bypasses provider selection and attempts real DML even in a memory test.

## Selectors & query sources

Build a fresh selector for each query. The same chain runs via Database.queryWithBinds in user mode by default or the current store’s source. Use fixed or validated identifiers and bind the values.

### `EchoSelector.of(String api).over(String fields)`

Returns EchoSelector. Call over before filters. An explicit projection opts into eligible caching. AccountSelector.fetch(fields) is an example of a typed factory.

The generic builder and the example Account factory both read the same store.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    List<Account> generic = (List<Account>) EchoSelector.of('Account').over('Id,Name').executeQuery();
    List<Account> typed = (List<Account>) AccountSelector.fetch('Id,Name').executeQuery();
    Assert.areEqual(generic[0].Id, typed[0].Id);
} finally { db.stop(); }
```

### `filter(String condition)`

Appends WHERE then AND for subsequent calls. In memory use a direct field with = :bind, or an ID or reference field with IN :bind and Set<Id>.

Each filter adds an AND condition. Bind both keys explicitly.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    List<Account> found = (List<Account>)EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key').filter('Name = :term')
        .bindParams(new Map<String,Object>{'key'=>a.Id,'term'=>'Acme'}).executeQuery();
    Assert.areEqual(1, found.size());
} finally { db.stop(); }
```

### `bindParams(Map<String,Object>)`

Merges parameters. Keys omit the colon. Do not concatenate user input into filter text.

Pass a Set of IDs for IN. The map key omits the colon.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    List<Account> found = (List<Account>)EchoSelector.of('Account').over('Id')
        .filter('Id IN :keys')
        .bindParams(new Map<String,Object>{'keys'=>new Set<Id>{a.Id}}).executeQuery();
    Assert.areEqual(a.Id,found[0].Id);
} finally { db.stop(); }
```

### `orderBy(String field) / setLimit(Integer cap)`

Append after filters, in this order. The memory selector sorts only by Name with optional ASC or DESC. Negative caps fail.

A limit of one returns an Account. Descending order puts Beta first.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Account>{new Account(Name='Beta')});
    Account latest = (Account)EchoSelector.of('Account').over('Id,Name')
        .orderBy('Name DESC').setLimit(1).executeQuery();
    Assert.areEqual('Beta', latest.Name);
} finally { db.stop(); }
```

### `toSOQL() → String`

Returns the built query with placeholders. Does not execute a read.

The generated statement retains the bind placeholder.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    Assert.areEqual('SELECT Id,Name FROM Account WHERE Id = :key', q.toSOQL());
} finally { db.stop(); }
```

### `executeQuery() → Object`

Cast to the target list. With setLimit(1) cast to one record and handle null.

A normal query returns a typed list. A limit of one can return null.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    List<Account> found = (List<Account>)q.executeQuery();
    Assert.areEqual(a.Id, found[0].Id);
    Account missing = (Account)EchoSelector.of('Account').over('Id')
        .filter('Name = :nameKey').bindParams(new Map<String,Object>{'nameKey'=>'Missing'})
        .setLimit(1).executeQuery();
    Assert.isNull(missing);
} finally { db.stop(); }
```

### `withoutCache() / refreshCache()`

Bypass the cache or force a fresh eligible read. Last call wins. Returns IEchoSelector.

The first call bypasses the cache. The second explicitly reloads eligible records.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    List<Account> direct = (List<Account>)q.withoutCache().executeQuery();
    List<Account> fresh = (List<Account>)q.refreshCache().executeQuery();
    Assert.areEqual(direct[0].Id, fresh[0].Id);
} finally { db.stop(); }
```

### `usingSource(EchoSelectorSource)`

On AbstractEchoSelector, before chaining interface methods. Overrides the current source for this builder and bypasses caching.

Supply a builder-local fake and inspect all six fetchRows arguments.

**EchoSelectorSourceTest.cls**

```apex
@IsTest
private class EchoSelectorSourceTest {
    private class FakeSource implements EchoSelectorSource {
        public List<SObject> fetchRows(String apiName, String projection, List<String> conditions,
                Map<String,Object> bindings, String sortField, Integer cap) {
            Assert.areEqual('Account',apiName);
            Assert.areEqual('Id, Name',projection);
            Assert.areEqual(new List<String>{'Name = :n'},conditions);
            Assert.areEqual('Demo',bindings.get('n'));
            Assert.areEqual('Name DESC',sortField);
            Assert.areEqual(1,cap);
            return new List<Account>{new Account(Name='Demo')};
        }
    }
    @IsTest static void injectForOneBuilder() {
        Integer beforeCount = Limits.getQueries();
        IEchoSelector request = EchoSelector.of('Account').over('Id, Name').usingSource(new FakeSource())
            .filter('Name = :n').bindParams(new Map<String,Object>{'n'=>'Demo'})
            .orderBy('Name DESC').setLimit(1);
        Assert.areEqual('SELECT Id, Name FROM Account WHERE Name = :n ORDER BY Name DESC LIMIT 1',request.toSOQL());
        Account result = (Account)request.executeQuery();
        Assert.areEqual('Demo',result.Name);
        Assert.areEqual(beforeCount,Limits.getQueries());
    }
}
```

**Apex**

```apex
// accountIds is a Set<Id>. Use a fresh builder per query.
List<Contact> people = (List<Contact>)EchoSelector.of('Contact')
    .over('Id,LastName,AccountId')
    .filter('AccountId IN :parents')
    .bindParams(new Map<String,Object>{'parents'=>accountIds})
    .executeQuery();

Account firstMatch = (Account)EchoSelector.of('Account')
    .over('Id,Name').filter('Name = :n')
    .bindParams(new Map<String,Object>{'n'=>'Acme'})
    .orderBy('Name ASC').setLimit(1).executeQuery();
```

Memory projections can read up to three parent hops. Arbitrary SOQL, subqueries and complex WHERE expressions are outside the memory contract. To stub a single request, implement the six-argument fetchRows method shown below.

**EchoSelectorSourceTest.cls**

```apex
@IsTest
private class EchoSelectorSourceTest {
    private class FakeSource implements EchoSelectorSource {
        public List<SObject> fetchRows(String apiName, String projection, List<String> conditions,
                Map<String,Object> bindings, String sortField, Integer cap) {
            Assert.areEqual('Account',apiName);
            Assert.areEqual('Id, Name',projection);
            Assert.areEqual(new List<String>{'Name = :n'},conditions);
            Assert.areEqual('Demo',bindings.get('n'));
            Assert.areEqual('Name DESC',sortField);
            Assert.areEqual(1,cap);
            return new List<Account>{new Account(Name='Demo')};
        }
    }
    @IsTest static void injectForOneBuilder() {
        Integer beforeCount = Limits.getQueries();
        IEchoSelector request = EchoSelector.of('Account').over('Id, Name').usingSource(new FakeSource())
            .filter('Name = :n').bindParams(new Map<String,Object>{'n'=>'Demo'})
            .orderBy('Name DESC').setLimit(1);
        Assert.areEqual('SELECT Id, Name FROM Account WHERE Name = :n ORDER BY Name DESC LIMIT 1',request.toSOQL());
        Account result = (Account)request.executeQuery();
        Assert.areEqual('Demo',result.Name);
        Assert.areEqual(beforeCount,Limits.getQueries());
    }
}
```

# Build automation

## Registry administration

Open Echo Registry from the App Launcher. Select the object and event, then edit an action. Choose Review changes to validate your edits. Use Download XML for version control or confirm Deploy to this org when authorized.

### `Echo_Flow_Actions`

Framework permission set for the five Flow actions. The Get Records and before-save editors also load choices through EchoGetRecords.

```bash
sf org assign permset -n Echo_Flow_Actions -o my-dev-org
```

### `Echo_Intake_User`

Optional demo permission set for the Managed Intake checkbox only. Assign Echo_Flow_Actions separately for the example Flows.

```bash
sf org assign permset -n Echo_Intake_User -o my-dev-org
```

### `Echo_Registry_Admin`

Grants Manage_Echo_Registry for listing and validating metadata. The user also needs appropriate org access.

Assign editor access to the default user of your development org. Replace the alias first.

**Terminal**

```bash
sf org assign permset -n Echo_Registry_Admin -o my-dev-org
```

### `EchoAdmin.listActions()`

Returns List<EchoAction__mdt> including inactive records.

As an authorized admin, list registrations including inactive entries.

**Apex · Execute Anonymous**

```apex
List<EchoAction__mdt> actions = EchoAdmin.listActions();
for (EchoAction__mdt item : actions) {
    System.debug(item.DeveloperName + ' active=' + item.Active__c);
}
```

### `EchoAdmin.validateDraft(String payload)`

Pass one serialized metadata record. Returns a confirmation string or throws AuraHandledException. It does not save the draft.

Check a draft locally before exporting the change. The deployed order is unchanged.

**Apex · Execute Anonymous**

```apex
EchoAction__mdt draft = EchoAction__mdt.getInstance('Clean_Number');
draft.ExecutionOrder__c=15;
System.debug(EchoAdmin.validateDraft(JSON.serialize(draft)));
```

### `Echo_Registry_Deployer`

Adds the Deploy_Echo_Registry permission. Both custom permissions are checked for deployments.

For authorized deployers only. Assign this in addition to the admin set. Replace the alias first.

**Terminal**

```bash
sf org assign permset -n Echo_Registry_Deployer -o my-dev-org
```

### `EchoAdmin.deployRegistry(payload, baselineJson)`

Serialized lists of drafts and original records. Returns an asynchronous deployment ID. Reload stale drafts before retrying. Check Deployment Status before relying on changes.

Metadata write if enabled. This example defaults to validation only. Review the proposed order in an isolated org, keep the baseline unchanged, and check Deployment Status after submission.

**Apex · Execute Anonymous**

```apex
Boolean submitChange = false;
EchoAction__mdt draft = EchoAction__mdt.getInstance('Clean_Number');
String baseline = JSON.serialize(new List<EchoAction__mdt>{draft});
draft.ExecutionOrder__c=15;
System.debug(EchoAdmin.validateDraft(JSON.serialize(draft)));
if (submitChange) {
    String payload = JSON.serialize(new List<EchoAction__mdt>{draft});
    Id job = EchoAdmin.deployRegistry(payload,baseline);
    System.debug(job);
}
```

### `EchoGetRecords.objectLabels() / fieldOptions(apiName)`

Editor helpers for object labels and field metadata such as filterable, sortable, relationship and editable flags.

Load object labels, then inspect the available Account fields for the editor.

**Apex · Execute Anonymous**

```apex
Map<String,String> labels = EchoGetRecords.objectLabels();
System.debug(labels.get('Account'));
List<Map<String,String>> fields = EchoGetRecords.fieldOptions('Account');
for (Map<String,String> field : fields) {
    if (field.get('filterable') == 'true') System.debug(field.get('value'));
}
```

**Apex**

```apex
// Read-only draft check for an authorized admin
EchoAction__mdt draft =
    EchoAction__mdt.getInstance('Validate_Number');
System.debug(EchoAdmin.validateDraft(JSON.serialize(draft)));
```

Direct metadata deployments change the org. Keep the corresponding XML in your repository. Editing an entry in the registry does not create a Salesforce record-triggered Flow.

## Registration fields · EchoAction__mdt

One custom metadata record registers one action for one object, operation and stage. Active registrations are grouped and sorted once per transaction.

### `DeveloperName / MasterLabel`

Unique API key and display label. Use the API key for switches and assertions.

The filename EchoAction.Validate_Number.md-meta.xml sets DeveloperName to Validate_Number. The label sets MasterLabel.

~~~xml
<label>Validate Number</label>
~~~

### `ObjectName__c / Operation__c`

Exact API name and INSERT, UPDATE, DELETE or UNDELETE.

Account on INSERT is independent of Task on INSERT.

~~~xml
<values>
    <field>ObjectName__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">Account</value>
</values>
<values>
    <field>Operation__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">INSERT</value>
</values>
~~~

### `Stage__c / ActionType__c`

BEFORE or AFTER with FLOW or APEX. Pair VALIDATION only with VALIDATION.

A validation action must use the validation stage.

~~~xml
<values>
    <field>Stage__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">VALIDATION</value>
</values>
<values>
    <field>ActionType__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">VALIDATION</value>
</values>
~~~

### `ExecutionOrder__c / Active__c`

Ascending numeric order within each object, operation and stage. Ties use developer name. Inactive records are skipped.

Order 10 places the active cleaning step ahead of normalization.

~~~xml
<values>
    <field>ExecutionOrder__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:double">10</value>
</values>
<values>
    <field>Active__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:boolean">true</value>
</values>
~~~

### `EntryCondition__c`

Optional Boolean eligibility formula. Blank selects all. Evaluated against the record as it reaches the action.

This condition runs only for intake Tasks.

~~~xml
<values>
    <field>EntryCondition__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">BEGINS(Subject, "[Intake] ")</value>
</values>
~~~

### `BypassPermission__c`

Optional custom permission API name. A holder skips this action.

Use the API name of an existing custom permission.

~~~xml
<values>
    <field>BypassPermission__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">Bypass_Intake_Check</value>
</values>
~~~

### `ApexClass__c`

Class implementing IEchoAction for APEX.

Point the class setting at IntakeNormalize.

~~~xml
<values>
    <field>ApexClass__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">IntakeNormalize</value>
</values>
~~~

### `FlowName__c / IncludePrior__c`

Autolaunched Flow API name. Enable prior input only when the Flow declares recordsPrior.

For this update Flow, declare both recordsIn and recordsPrior as input collections.

~~~xml
<values>
    <field>FlowName__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">Track_Account_Changes</value>
</values>
<values>
    <field>IncludePrior__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:boolean">true</value>
</values>
~~~

### `Formula__c / ErrorMessage__c`

Required for VALIDATION. True adds the configured error. When multiple rules reject the same row at the same field or record level, Echo joins their messages with a vertical bar in execution order.

A true formula shows the configured message.

~~~xml
<values>
    <field>Formula__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">OR(ISBLANK(AccountNumber), NOT(REGEX(AccountNumber, "AC-[0-9]+")))</value>
</values>
<values>
    <field>ErrorMessage__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">Use AC- followed by digits.</value>
</values>
~~~

### `ErrorField__c`

Optional field API name. Leave blank for a record-level error.

The error appears on AccountNumber. Omit ErrorField__c for a record-level error.

~~~xml
<values>
    <field>ErrorField__c</field>
    <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">AccountNumber</value>
</values>
~~~

### Complete registration

**Validate_Number · CMDT XML**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomMetadata xmlns="http://soap.sforce.com/2006/04/metadata">
    <label>Validate Number</label>
    <protected>false</protected>
    <values>
        <field>ObjectName__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">Account</value>
    </values>
    <values>
        <field>Operation__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">INSERT</value>
    </values>
    <values>
        <field>Stage__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">VALIDATION</value>
    </values>
    <values>
        <field>ActionType__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">VALIDATION</value>
    </values>
    <values>
        <field>ExecutionOrder__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:double">30</value>
    </values>
    <values>
        <field>Active__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:boolean">true</value>
    </values>
    <values>
        <field>EntryCondition__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">Managed_Intake__c</value>
    </values>
    <values>
        <field>Formula__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">OR(ISBLANK(AccountNumber), NOT(REGEX(AccountNumber, "AC-[0-9]+")))</value>
    </values>
    <values>
        <field>ErrorField__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">AccountNumber</value>
    </values>
    <values>
        <field>ErrorMessage__c</field>
        <value xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xsi:type="xsd:string">Use AC- followed by digits.</value>
    </values>
</CustomMetadata>
```

To register a new action in source, create customMetadata/EchoAction.Your_Key.md-meta.xml. Change the label, object, stage and payload. Deploy it alongside the class or Flow it references.

## Triggers & Apex actions

For each object, wire one trigger to the engine. Implement IEchoAction for reusable Apex steps. Provide an accessible no-argument constructor and handle the entire selected batch.

### `EchoEngine.fromTrigger()`

Static void. Requires a native trigger and the platform provider. Before dispatch runs BEFORE then VALIDATION. After dispatch runs AFTER.

Use this existing trigger as the wiring pattern. Register each object once.

**AccountAutomation.trigger**

```apex
trigger AccountAutomation on Account (
    before insert, before update, before delete,
    after insert, after update, after delete, after undelete
) {
    EchoEngine.fromTrigger();
}
```

### `EchoEngine.validateAction(EchoAction__mdt)`

Static void. Checks object, operation, stage, type, order, formulas and type-specific settings. A class name must resolve. A Flow name must be present. Run a test to verify the interface and Flow inputs.

Check a deployed validation before attempting a save. Invalid settings throw ConfigurationException.

**Apex · Execute Anonymous**

```apex
EchoAction__mdt item = EchoAction__mdt.getInstance('Validate_Number');
EchoEngine.validateAction(item);
```

### `IEchoAction.execute(EchoContext ctx)`

Instance method returning void. Edit eligible rows before save. After save, pass related rows to ctx.store.

Register this implementation as BEFORE APEX on Account insert. It mutates the selected rows.

**IntakeNormalize.cls**

```apex
public inherited sharing class IntakeNormalize implements IEchoAction {
    public void execute(EchoContext ctx) {
        for (SObject item : ctx.newRecords) {
            Account a = (Account)item;
            if (a.AccountNumber != null) a.AccountNumber = a.AccountNumber.toUpperCase();
        }
    }
}
```

### `EchoEngine.ConfigurationException`

Raised for bad configuration, invalid execution context or a thirteenth nested dispatch. Twelve active dispatch frames are allowed. The guard counts nesting, not the number of registered actions.

An invalid stage fails even without DML.

**Apex · inside an @IsTest method**

```apex
try {
    EchoEngine.validateAction(new EchoAction__mdt(
        DeveloperName='Bad_Stage', ObjectName__c='Account',
        ExecutionOrder__c=10, Operation__c='INSERT',
        Stage__c='UNKNOWN', ActionType__c='FLOW'));
    Assert.fail('Expected a configuration error');
} catch (EchoEngine.ConfigurationException ex) {
    Assert.isTrue(ex.getMessage().contains('Bad_Stage'));
}
```

**AccountAutomation.trigger**

```apex
trigger AccountAutomation on Account (
    before insert, before update, before delete,
    after insert, after update, after delete, after undelete
) {
    EchoEngine.fromTrigger();
}
```

**IntakeNormalize.cls**

```apex
public inherited sharing class IntakeNormalize implements IEchoAction {
    public void execute(EchoContext ctx) {
        for (SObject item : ctx.newRecords) {
            Account a = (Account)item;
            if (a.AccountNumber != null) a.AccountNumber = a.AccountNumber.toUpperCase();
        }
    }
}
```

For a new object, adapt the trigger name and object, deploy it, then register actions for that object. The memory provider dispatches without a trigger, so test the native wiring separately.

## Production bypasses · EchoAutomation

**Since 3.9**

Use EchoAutomation in trusted Apex for imports, repairs or backfills. Each call opens one exclusion for the running user in this transaction. It applies to subsequent Echo dispatches, including nested writes, until close(). Keep the handle and close it in finally. Each asynchronous transaction needs its own scope.

Grant the Echo_Bypass_Automation permission set to the running user. Bypassing a validation also requires Echo_Bypass_Validation, even by developer name. Both sets grant matching custom permissions. Assigning them alone skips nothing. EchoAutomation checks actual grants even during persona tests. For test-only controls use the Echo session switches.

Only registered Echo actions are affected. Native Salesforce rules, unrelated triggers, record-triggered Flows and test mocks keep their own behavior. Filtering happens before entry conditions. The INFO debug line ECHO_BYPASS and the BYPASSED test trace event describe an excluded registration and its candidate batch. Neither proves which records would have qualified.

Nested scopes combine exclusions. Close the most recent first. A failed close leaves the stack unchanged. Missing permissions, invalid pairs and incorrect close order raise EchoAutomation.BypassException. FLOW and APEX support BEFORE or AFTER. VALIDATION pairs only with VALIDATION.

### `disable(SObjectType, ActionType, Stage)`

Skip after-save Flows on Account only.

```apex
EchoAutomation handle = EchoAutomation.disable(Account.SObjectType, EchoAutomation.ActionType.FLOW, EchoAutomation.Stage.AFTER);
try {
    EchoStore.current().insertRecords(new List<Account>{
        new Account(Name='Import', AccountNumber='AC-42')
    });
} finally {
    handle.close();
}
```

### `disable(SObjectType, ActionType)`

Skip registered Flows at every stage on Account only.

```apex
EchoAutomation handle = EchoAutomation.disable(Account.SObjectType, EchoAutomation.ActionType.FLOW);
try {
    EchoStore.current().insertRecords(new List<Account>{
        new Account(Name='Import', AccountNumber='AC-42')
    });
} finally {
    handle.close();
}
```

### `disable(SObjectType, Stage)`

Skip all after-save actions on Account only.

```apex
EchoAutomation handle = EchoAutomation.disable(Account.SObjectType, EchoAutomation.Stage.AFTER);
try {
    EchoStore.current().insertRecords(new List<Account>{
        new Account(Name='Import', AccountNumber='AC-42')
    });
} finally {
    handle.close();
}
```

### `disable(ActionType, Stage)`

Skip after-save Flows across all objects, including child writes.

```apex
EchoAutomation handle = EchoAutomation.disable(EchoAutomation.ActionType.FLOW, EchoAutomation.Stage.AFTER);
try {
    EchoStore.current().insertRecords(new List<Account>{
        new Account(Name='Import', AccountNumber='AC-42')
    });
} finally {
    handle.close();
}
```

### `disable(ActionType)`

Skip registered Flows at every stage across all objects, including child writes.

```apex
EchoAutomation handle = EchoAutomation.disable(EchoAutomation.ActionType.FLOW);
try {
    EchoStore.current().insertRecords(new List<Account>{
        new Account(Name='Import', AccountNumber='AC-42')
    });
} finally {
    handle.close();
}
```

### `disable(Stage)`

Skip all after-save actions across all objects, including child writes.

```apex
EchoAutomation handle = EchoAutomation.disable(EchoAutomation.Stage.AFTER);
try {
    EchoStore.current().insertRecords(new List<Account>{
        new Account(Name='Import', AccountNumber='AC-42')
    });
} finally {
    handle.close();
}
```

### `disableAction(String)`

Use the exact developer name of an active registration. This example requires the intake demo.

```apex
EchoAutomation handle = EchoAutomation.disableAction('Welcome_Task');
try {
    EchoStore.current().insertRecords(new List<Account>{
        new Account(Name='Import', Managed_Intake__c=true, AccountNumber='AC-42')
    });
} finally {
    handle.close();
}
```

### `close()`

Restore the previous selection, even if a write throws. This example needs both permissions.

```apex
EchoAutomation flows = EchoAutomation.disable(Account.SObjectType,
    EchoAutomation.ActionType.FLOW);
try {
    EchoAutomation rules = EchoAutomation.disable(Account.SObjectType,
        EchoAutomation.Stage.VALIDATION);
    try {
        EchoStore.current().insertRecords(new List<Account>{
            new Account(Name='Legacy account')
        });
    } finally {
        rules.close();
    }
    // Account validation is back. Account Flows are still excluded.
} finally {
    flows.close();
}
```

### `isDisabled(EchoAction__mdt)`

Check only the active production scopes. This predicate does not evaluate entry conditions, metadata bypass permissions or test switches.

```apex
EchoAction__mdt item = EchoAction__mdt.getInstance('Welcome_Task');
if (item != null && EchoAutomation.isDisabled(item)) {
    System.debug('Welcome task excluded by a scope');
}
```

## Action data · EchoContext

The engine constructs one context for each action. Entry conditions filter the batch before you receive it.

### `objectName / operation / phase`

String API name, INSERT / UPDATE / DELETE / UNDELETE, and BEFORE / VALIDATION / AFTER. Undelete is native after-only.

Restrict the implementation to Account before-update dispatch.

**Apex action class**

```apex
public inherited sharing class InspectAccount implements IEchoAction {
    public void execute(EchoContext ctx) {
        if (ctx.objectName != 'Account' || ctx.operation != 'UPDATE' ||
            ctx.phase != 'BEFORE') return;
        System.debug(ctx.rows.size());
    }
}
```

### `rows`

List<SObject> of eligible rows. On delete these are the prior rows.

Read the eligible records, including rows provided on delete.

**Apex action class**

```apex
public inherited sharing class InspectAccount implements IEchoAction {
    public void execute(EchoContext ctx) {
        for (SObject item : ctx.rows) {
            System.debug(item.Id);
        }
    }
}
```

### `newRecords / oldRecords`

Lists. New is empty for delete. Old is populated when a prior map exists.

On update the filtered lists have matching positions.

**Apex action class**

```apex
public inherited sharing class InspectAccount implements IEchoAction {
    public void execute(EchoContext ctx) {
        if (ctx.operation != 'UPDATE') return;
        for (Integer i=0; i<ctx.newRecords.size(); i++) {
            System.debug(ctx.oldRecords[i].get('Name'));
            System.debug(ctx.newRecords[i].get('Name'));
        }
    }
}
```

### `newMap / oldMap`

Map<Id,SObject>. New is null for delete and pre-save insert. Old is null without a prior map. Each map is restricted to this action’s rows.

On Account update, compare snapshots by ID.

**Apex action class**

```apex
public inherited sharing class InspectAccount implements IEchoAction {
    public void execute(EchoContext ctx) {
        if (ctx.operation != 'UPDATE') return;
        for (Id key : ctx.newMap.keySet()) {
            Account oldRow = (Account)ctx.oldMap.get(key);
            Account newRow = (Account)ctx.newMap.get(key);
            if (newRow.Name != oldRow.Name) System.debug(key);
        }
    }
}
```

### `store`

Current IEchoStore. Batch writes once outside the loop.

Write related records once per Account batch after insert.

**IntakeReview.cls**

```apex
public inherited sharing class IntakeReview implements IEchoAction {
    public void execute(EchoContext ctx) {
        List<Task> tasks = new List<Task>();
        for (SObject item : ctx.newRecords) {
            Account a = (Account)item;
            tasks.add(new Task(WhatId=a.Id,Subject='[Intake] Review ' + a.AccountNumber));
        }
        ctx.store.insertRecords(tasks);
    }
}
```

**IntakeReview.cls**

```apex
public inherited sharing class IntakeReview implements IEchoAction {
    public void execute(EchoContext ctx) {
        List<Task> tasks = new List<Task>();
        for (SObject item : ctx.newRecords) {
            Account a = (Account)item;
            tasks.add(new Task(WhatId=a.Id,Subject='[Intake] Review ' + a.AccountNumber));
        }
        ctx.store.insertRecords(tasks);
    }
}
```

**Apex**

```apex
// Inside execute(ctx) for an Account UPDATE action
for (SObject item : ctx.newRecords) {
    Account nowRow = (Account)item;
    Account oldRow = (Account)ctx.oldMap.get(item.Id);
    if (nowRow.Name != oldRow.Name) {
        System.debug('Account name changed for ' + item.Id);
    }
}
```

## Formulas & parent records

Entry conditions and rejection rules use the Boolean formula compiler. A true entry condition selects a record. A true rejection formula blocks it.

### `EchoFormula.plan(api, op, expression)`

Returns a transaction-cached plan keyed by all three strings. Use the object API name and uppercase operation.

Compile once and evaluate the same insert predicate against two rows.

**Apex · inside an @IsTest method**

```apex
EchoFormula rule = EchoFormula.plan('Account','INSERT','ISBLANK(Phone)');
Assert.areEqual(new List<Boolean>{true,false}, rule.evaluateRows(
    new List<SObject>{new Account(), new Account(Phone='123')}, null));
```

### `evaluateRows(rows, prior)`

Returns List<Boolean> aligned with List<SObject>. Provide Map<Id,SObject> for UPDATE change checks. Parent records load via selectors.

Provide an old map for update comparisons. The supplied records do not need to be written again.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoFormula rule = EchoFormula.plan('Account','UPDATE','ISCHANGED(Name)');
    List<Boolean> flags = rule.evaluateRows(
        new List<SObject>{new Account(Id=a.Id, Name='Edited')},
        new Map<Id,SObject>{a.Id=>db.findById(a.Id)});
    Assert.isTrue(flags[0]);
} finally { db.stop(); }
```

### `ISNEW() / ISCHANGED(Field)`

Insert check and direct field change check. Without an update snapshot, ISCHANGED is false outside UPDATE. Missing required UPDATE snapshots raise a configuration error.

The old snapshot has Name equal to Acme. The new name is different.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoFormula rule = EchoFormula.plan('Account','UPDATE',
        'AND(NOT(ISNEW()), ISCHANGED(Name))');
    Assert.isTrue(rule.evaluateRows(new List<SObject>{
        new Account(Id=a.Id, Name='Beta')}, new Map<Id,SObject>{a.Id=>a})[0]);
} finally { db.stop(); }
```

### `PRIORVALUE(Field)`

Use a complete comparison to a literal. Outside UPDATE the current row supplies the value. Up to three prior/change checks combined per expression.

Compare the old name to a literal before changing an Account name.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoFormula rule = EchoFormula.plan('Account','UPDATE',
        'AND(ISCHANGED(Name), PRIORVALUE(Name) = "Acme")');
    Assert.isTrue(rule.evaluateRows(new List<SObject>{
        new Account(Id=a.Id, Name='Beta')}, new Map<Id,SObject>{a.Id=>a})[0]);
} finally { db.stop(); }
```

### `Relationship paths`

Up to three non-polymorphic parent hops per path and five distinct links per formula. No spaces around dots. Direct formula calls can fail on inaccessible parents. Registered native validation loads parents in system mode. Missing parents can still cause errors.

The Contact points to the seeded Account. Parent lookup stays in memory.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoFormula rule = EchoFormula.plan('Contact','INSERT','Account.Name = "Acme"');
    Contact child = new Contact(LastName='Smith',AccountId=a.Id);
    Assert.isTrue(rule.evaluateRows(new List<SObject>{child},null)[0]);
} finally { db.stop(); }
```

### `Globals`

Examples in the project cover $User.Id, $Profile.Name, $Permission and $CustomMetadata. Availability follows the formula compiler and org context.

Evaluate each expression separately. Permission and metadata results depend on the current org and user.

**Apex · Execute Anonymous**

```apex
for (String expr : new List<String>{
    'NOT(ISBLANK($User.Id))', 'NOT(ISBLANK($Profile.Name))',
    '$Permission.Manage_Echo_Registry',
    '$CustomMetadata.EchoAction__mdt.Clean_Number.Active__c'
}) {
    System.debug(EchoFormula.plan('Account','INSERT',expr)
        .evaluateRows(new List<SObject>{new Account()},null));
}
```

### `Syntax`

Maximum 255 characters per expression. Double-quoted strings. No comments. Validate in the target org.

Use double quotes for string literals. This example rejects a missing or malformed Account number.

**Boolean formula**

```text
OR(ISBLANK(AccountNumber), NOT(REGEX(AccountNumber, "AC-[0-9]+")))
```

**Apex**

```apex
EchoFormula rule = EchoFormula.plan(
    'Account', 'INSERT', 'AND(ISNEW(), ISBLANK(AccountNumber))'
);
List<Boolean> rejected = rule.evaluateRows(
    new List<SObject>{new Account(Name='Acme')}, null
);
Assert.isTrue(rejected[0]);
```

**Independent expressions**

```text
AND(ISCHANGED(Name), PRIORVALUE(Name) = "Protected")

AND(ISCHANGED(Name), Parent.Name = "Protected")

AND(NOT(ISBLANK($User.Id)), NOT(ISBLANK($Profile.Name)))

$Permission.Manage_Echo_Registry

$CustomMetadata.EchoAction__mdt.Clean_Number.Active__c
```

With caching enabled, multiple validation actions can share parent preparation. For gated actions the engine prepares the entry condition first and evaluates the rejection formula only for selected rows.

## Flow actions

Build an autolaunched Flow without a record trigger. Declare an input record collection named recordsIn with the registered object type. Optionally add recordsPrior of the same type. The engine starts one interview per selected action batch and ignores output variables.

### `Echo - Update Triggering Records`

EchoBeforeSave.run. Before insert or update only. Pass every eligible record exactly once in the original order, plus fields as comma-separated writable API names. Omitting rows, reordering or including Id is invalid.

The registered before Flow supplies the ordered collection to EchoBeforeSave.run. Calling the invocable outside this Flow context fails. Inspect the actionCalls element.

**Intake_Clean_Numbers.flow-meta.xml**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<Flow xmlns="http://soap.sforce.com/2006/04/metadata">
    <actionCalls>
        <name>Save_Changes</name>
        <label>Update Triggering Records</label>
        <locationX>120</locationX>
        <locationY>490</locationY>
        <actionName>EchoBeforeSave</actionName>
        <actionType>apex</actionType>
        <dataTypeMappings><typeName>T__records</typeName><typeValue>Account</typeValue></dataTypeMappings>
        <flowTransactionModel>CurrentTransaction</flowTransactionModel>
        <inputParameters><name>fields</name><value><stringValue>AccountNumber</stringValue></value></inputParameters>
        <inputParameters><name>records</name><value><elementReference>changedAccounts</elementReference></value></inputParameters>
        <nameSegment>EchoBeforeSave</nameSegment>
    </actionCalls>
    <apiVersion>65.0</apiVersion>
    <assignments>
        <name>Build_Result</name>
        <label>Build Result</label>
        <locationX>390</locationX>
        <locationY>290</locationY>
        <assignmentItems>
            <assignToReference>Each_Account.AccountNumber</assignToReference>
            <operator>Assign</operator>
            <value><elementReference>computedText</elementReference></value>
        </assignmentItems>
        <assignmentItems>
            <assignToReference>changedAccounts</assignToReference>
            <operator>Add</operator>
            <value><elementReference>Each_Account</elementReference></value>
        </assignmentItems>
        <connector><targetReference>Each_Account</targetReference></connector>
    </assignments>
    <formulas>
        <name>computedText</name>
        <dataType>String</dataType>
        <expression>SUBSTITUTE({!Each_Account.AccountNumber}, " ", "")</expression>
    </formulas>
    <interviewLabel>Intake Clean Numbers {!$Flow.CurrentDateTime}</interviewLabel>
    <label>Intake Clean Numbers</label>
    <loops>
        <name>Each_Account</name>
        <label>Each Account</label>
        <locationX>110</locationX>
        <locationY>160</locationY>
        <collectionReference>recordsIn</collectionReference>
        <iterationOrder>Asc</iterationOrder>
        <nextValueConnector><targetReference>Build_Result</targetReference></nextValueConnector>
        <noMoreValuesConnector><targetReference>Save_Changes</targetReference></noMoreValuesConnector>
    </loops>
    <processType>AutoLaunchedFlow</processType>
    <start>
        <locationX>110</locationX>
        <locationY>0</locationY>
        <connector><targetReference>Each_Account</targetReference></connector>
    </start>
    <status>Active</status>
    <variables>
        <name>recordsIn</name>
        <dataType>SObject</dataType>
        <isCollection>true</isCollection>
        <isInput>true</isInput>
        <isOutput>false</isOutput>
        <objectType>Account</objectType>
    </variables>
    <variables>
        <name>changedAccounts</name>
        <dataType>SObject</dataType>
        <isCollection>true</isCollection>
        <isInput>false</isInput>
        <isOutput>false</isOutput>
        <objectType>Account</objectType>
    </variables>
</Flow>
```

### `Echo - Get Records`

EchoGetRecords.run. Returns a matches collection per request. See the Get Records section for filter settings.

Look up the seeded Account through the object-wide mode.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.scopeMode='OBJECT'; r.targetObject='Account'; r.fields='Name';
    List<EchoGetRecords.Result> found = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    Assert.areEqual(a.Id, found[0].matches[0].Id);
} finally { db.stop(); }
```

### `Echo - Create Records`

EchoCreateRecords.run. Pass a collection of new rows without IDs.

Create one Task for the seeded Account.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCreateRecords.Request r = new EchoCreateRecords.Request();
    r.records = new List<SObject>{new Task(WhatId=a.Id, Subject='Call Acme')};
    EchoCreateRecords.run(new List<EchoCreateRecords.Request>{r});
    Assert.areEqual(1, db.count(Task.SObjectType));
} finally { db.stop(); }
```

### `Echo - Update Records`

EchoUpdateRecords.run. Supply existing IDs. This performs a new write, which can run automation again.

The update action performs a new save on an existing ID.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoUpdateRecords.Request r = new EchoUpdateRecords.Request();
    r.records = new List<SObject>{new Account(Id=a.Id, Name='Acme HQ')};
    EchoUpdateRecords.run(new List<EchoUpdateRecords.Request>{r});
    Assert.areEqual('Acme HQ', db.findById(a.Id).get('Name'));
} finally { db.stop(); }
```

### `Echo - Delete Records`

EchoDeleteRecords.run. Supply existing IDs to remove.

Delete the existing Account in the selected store.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoDeleteRecords.Request r = new EchoDeleteRecords.Request();
    r.records = new List<SObject>{new Account(Id=a.Id)};
    EchoDeleteRecords.run(new List<EchoDeleteRecords.Request>{r});
    Assert.areEqual(0, db.count(Account.SObjectType));
} finally { db.stop(); }
```

### `Write contract`

Each class defines its own Request with records of type List<SObject>. The write methods return void. Use one concrete type per call. Collect inside the loop and invoke once afterward.

The shared helper merges two requests for the same object and operation into one batch.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoWrite.Request first = new EchoWrite.Request();
    first.operation='INSERT';
    first.records=new List<SObject>{new Contact(AccountId=a.Id,LastName='Lee')};
    EchoWrite.Request second = new EchoWrite.Request();
    second.operation='INSERT';
    second.records=new List<SObject>{new Contact(AccountId=a.Id,LastName='Li')};
    EchoWrite.applyWrites(new List<EchoWrite.Request>{first,second});
    Assert.areEqual(2, db.count(Contact.SObjectType));
} finally { db.stop(); }
```

**Apex**

```apex
// Apex equivalent of the Create Records action.
// accountId is an existing Account ID in the selected store.
EchoCreateRecords.Request req = new EchoCreateRecords.Request();
req.records = new List<SObject>{
    new Task(WhatId=accountId, Subject='[Intake] Follow up')
};
EchoCreateRecords.run(new List<EchoCreateRecords.Request>{req});
```

The Flow receives cloned records. An Assignment alone cannot update the triggering rows. Update Triggering Records applies selected fields to the live context. Call it from a registered before Flow. Native Flow record elements and arbitrary Apex actions can still access Salesforce directly.

## Get Records & filters

To find all Contacts belonging to a batch of Accounts, use Related mode. Match the input Account Id to Contact.AccountId. Each interview receives its own collection, including an empty collection when nothing matches.

### `scopeMode`

RELATED by default. OBJECT queries the target without a source collection.

Use OBJECT for all Contacts in this isolated store.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Contact>{
        new Contact(AccountId=a.Id, LastName='Smith'),
        new Contact(AccountId=a.Id, LastName='Jones')
    });
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.targetObject='Contact';
    r.fields='LastName,Email';
    r.scopeMode='RELATED';
    r.sourceField='Id';
    r.matchField='AccountId';
    r.records=new List<SObject>{a};
    r.scopeMode='OBJECT';
    r.records=null; r.sourceField=null; r.matchField=null;
    List<EchoGetRecords.Result> results = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    System.debug(results[0].matches);
} finally { db.stop(); }
```

### `records / sourceField / matchField`

RELATED requires a source collection and ID or lookup keys. An input Account.Id can match Contact.AccountId. Empty keys produce no related matches.

The two Contacts match this Account ID.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Contact>{
        new Contact(AccountId=a.Id, LastName='Smith'),
        new Contact(AccountId=a.Id, LastName='Jones')
    });
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.targetObject='Contact';
    r.fields='LastName,Email';
    r.scopeMode='RELATED';
    r.sourceField='Id';
    r.matchField='AccountId';
    r.records=new List<SObject>{a};
    r.records=new List<SObject>{a};
    r.sourceField='Id'; r.matchField='AccountId';
    List<EchoGetRecords.Result> results = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    System.debug(results[0].matches);
} finally { db.stop(); }
```

### `targetObject / fields`

Queryable object API name and comma-separated direct output fields. Id and the related match key are added automatically.

Select Email and LastName. The related match key and ID are also supplied.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Contact>{
        new Contact(AccountId=a.Id, LastName='Smith'),
        new Contact(AccountId=a.Id, LastName='Jones')
    });
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.targetObject='Contact';
    r.fields='LastName,Email';
    r.scopeMode='RELATED';
    r.sourceField='Id';
    r.matchField='AccountId';
    r.records=new List<SObject>{a};
    r.targetObject='Contact';
    r.fields='Email,LastName';
    List<EchoGetRecords.Result> results = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    System.debug(results[0].matches);
} finally { db.stop(); }
```

### `criteriaJson`

Optional 1–8 conditions. Logic accepts AND, OR or numbered expressions such as 1 AND (2 OR 3). Reference every condition. Up to 120 logic characters and 40 tokens.

Only Smith matches the first condition and either of the remaining checks.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Contact>{
        new Contact(AccountId=a.Id, LastName='Smith'),
        new Contact(AccountId=a.Id, LastName='Jones')
    });
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.targetObject='Contact';
    r.fields='LastName,Email';
    r.scopeMode='RELATED';
    r.sourceField='Id';
    r.matchField='AccountId';
    r.records=new List<SObject>{a};
    r.criteriaJson='{"logic":"1 AND (2 OR 3)","conditions":['+
        '{"field":"LastName","op":"starts","value":"S"},'+
        '{"field":"Email","op":"blank"},'+
        '{"field":"LastName","op":"ends","value":"th"}]}';
    List<EchoGetRecords.Result> results = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    System.debug(results[0].matches);
} finally { db.stop(); }
```

### `field / op`

Filter fields can traverse up to three unambiguous parents. Operators include eq, ne, lt, le, gt, ge, contains, starts, ends, blank, filled, in and notIn. Availability depends on field type.

Filter Contacts by their parent Account name.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Contact>{
        new Contact(AccountId=a.Id, LastName='Smith'),
        new Contact(AccountId=a.Id, LastName='Jones')
    });
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.targetObject='Contact';
    r.fields='LastName,Email';
    r.scopeMode='RELATED';
    r.sourceField='Id';
    r.matchField='AccountId';
    r.records=new List<SObject>{a};
    r.criteriaJson='{"logic":"AND","conditions":['+
        '{"field":"Account.Name","op":"eq","value":"Acme"}]}';
    List<EchoGetRecords.Result> results = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    System.debug(results[0].matches);
} finally { db.stop(); }
```

### `value / binding / slot`

Use a literal value or slots 1–8 for input, numeric, date, datetime or boolean resources. For in / notIn use matching collections such as inputList1 with binding inputList and slot 1.

Supply a typed collection for the IN operator. Only Jones matches.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Contact>{
        new Contact(AccountId=a.Id, LastName='Smith'),
        new Contact(AccountId=a.Id, LastName='Jones')
    });
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.targetObject='Contact';
    r.fields='LastName,Email';
    r.scopeMode='RELATED';
    r.sourceField='Id';
    r.matchField='AccountId';
    r.records=new List<SObject>{a};
    r.inputList1=new List<String>{'Jones','Lopez'};
    r.criteriaJson='{"logic":"AND","conditions":['+
        '{"field":"LastName","op":"in","binding":"inputList","slot":1}]}';
    List<EchoGetRecords.Result> results = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    System.debug(results[0].matches);
} finally { db.stop(); }
```

### `sortBy / sorting`

Direct supported sortable field with ASC or DESC. Picklist sorting is excluded.

Return Smith before Jones using descending order.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Contact>{
        new Contact(AccountId=a.Id, LastName='Smith'),
        new Contact(AccountId=a.Id, LastName='Jones')
    });
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.targetObject='Contact';
    r.fields='LastName,Email';
    r.scopeMode='RELATED';
    r.sourceField='Id';
    r.matchField='AccountId';
    r.records=new List<SObject>{a};
    r.sortBy='LastName';
    r.sorting='DESC';
    List<EchoGetRecords.Result> results = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    System.debug(results[0].matches);
} finally { db.stop(); }
```

### `maxRows`

Optional 1–50,000 per interview. Several requests may share a larger query and apply their own caps afterward.

Keep the first alphabetic result, Jones.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    db.insertRecords(new List<Contact>{
        new Contact(AccountId=a.Id, LastName='Smith'),
        new Contact(AccountId=a.Id, LastName='Jones')
    });
    EchoGetRecords.Request r = new EchoGetRecords.Request();
    r.targetObject='Contact';
    r.fields='LastName,Email';
    r.scopeMode='RELATED';
    r.sourceField='Id';
    r.matchField='AccountId';
    r.records=new List<SObject>{a};
    r.sortBy='LastName';
    r.sorting='ASC';
    r.maxRows=1;
    List<EchoGetRecords.Result> results = EchoGetRecords.run(
        new List<EchoGetRecords.Request>{r});
    System.debug(results[0].matches);
} finally { db.stop(); }
```

### `run(List<Request>)`

Returns List<Result> in request order. Keep the same configuration across requests. Bound values and caps can vary. Very large combined filters can exceed the 95,000-character query guard.

The two interviews share the configuration but bind different names. Results follow request order.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    List<EchoGetRecords.Request> requests = new List<EchoGetRecords.Request>();
    for (String term : new List<String>{'Acme','Beta'}) {
        EchoGetRecords.Request r = new EchoGetRecords.Request();
        r.scopeMode='OBJECT'; r.targetObject='Account'; r.fields='Name';
        r.criteriaJson='{"logic":"AND","conditions":[{"field":"Name","op":"eq","slot":1}]}';
        r.input1=term;
        requests.add(r);
    }
    List<EchoGetRecords.Result> answers = EchoGetRecords.run(requests);
    Assert.areEqual(1, answers[0].matches.size());
    Assert.areEqual(0, answers[1].matches.size());
} finally { db.stop(); }
```

**Apex**

```apex
// accounts is a List<Account> with assigned IDs.
EchoGetRecords.Request r = new EchoGetRecords.Request();
r.scopeMode = 'RELATED';
r.records = accounts;
r.sourceField = 'Id';
r.targetObject = 'Contact';
r.matchField = 'AccountId';
r.fields = 'Id,LastName,Email';
r.input1 = 'S';
r.criteriaJson = '{"logic":"AND","conditions":[' +
    '{"field":"LastName","op":"starts","slot":1,"binding":"input"}]}';
r.sortBy = 'LastName';
r.sorting = 'ASC';
r.maxRows = 10;
List<EchoGetRecords.Result> result = EchoGetRecords.run(
    new List<EchoGetRecords.Request>{r}
);
List<SObject> contacts = result[0].matches;
```

**Contact filter · JSON**

```json
{"logic":"1 AND (2 OR 3)","conditions":[
  {"field":"Account.BillingCity","op":"eq","value":"Berlin"},
  {"field":"LastName","op":"starts","value":"S"},
  {"field":"Email","op":"filled"}
]}
```

In Flow Builder the custom editor builds these settings. The low-level memory selector supports a smaller filter language. The Get Records adapter evaluates richer conditions in memory.

# Test behavior

## Test switches

These Echo methods are test-only. Switches affect later writes in this session, including nested writes. Two separate calls skip anything matching either switch. Pass both arguments in one call to skip only actions matching both. resetActions() clears exclusions and the allowlist. Records and trace history stay intact.

### `disable(Echo.ActionType)`

Skip registered FLOW, APEX or VALIDATION actions across all objects and stages. Mocks still run.

Allow an invalid number for this isolated test only.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    db.disable(Echo.ActionType.VALIDATION);
    CustomerService.onboard(new List<Account>{
        new Account(Name='Acme', AccountNumber='oops', Managed_Intake__c=true)
    });
    Assert.areEqual(2, db.count(Task.SObjectType));
} finally { db.stop(); }
```

### `disableAction(String)`

Skip one CMDT developer name, for example Welcome_Task.

Only the review Task survives.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    db.disableAction('Welcome_Task');
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    Assert.areEqual(1, db.count(Task.SObjectType));
} finally { db.stop(); }
```

### `disable(Echo.Stage)` · Since 3.9

Skip an entire stage (BEFORE, VALIDATION or AFTER), including mocks registered for that stage.

Before actions and validation still run. No Tasks are created.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    db.disable(Echo.Stage.AFTER);
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    Assert.areEqual('AC-42', db.findById(a.Id).get('AccountNumber'));
    Assert.areEqual(0, db.count(Task.SObjectType));
} finally { db.stop(); }
```

### `disable(Echo.ActionType, Echo.Stage)` · Since 3.9

Skip registered actions matching both type and stage. Mocks still run. FLOW and APEX support BEFORE or AFTER. VALIDATION pairs only with VALIDATION. Invalid pairs throw Echo.MemoryException.

Skip the welcome Flow. The cleanup Flow still runs before save and the Apex handler still creates a review Task after save.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    db.disable(Echo.ActionType.FLOW, Echo.Stage.AFTER);
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    Assert.areEqual('AC-42', db.findById(a.Id).get('AccountNumber'));
    db.expectAction('Clean_Number').executedOnce();
    db.expectAction('Review_Task').executedOnce();
    db.expectAction('Welcome_Task').neverExecuted();
    Assert.areEqual(1, db.count(Task.SObjectType));
} finally { db.stop(); }
```

### `enableOnly(Set<String>)`

Replace the allowlist. Existing exclusions still win. Include Task_Note if you need that child action.

The space remains because only the uppercase step runs.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    db.enableOnly(new Set<String>{'Normalize_Number'});
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    Assert.areEqual('AC- 42', db.findById(a.Id).get('AccountNumber'));
} finally { db.stop(); }
```

### `resetActions()`

Remove exclusions and the allowlist. Leaves cache settings unchanged.

The second save runs all actions again. Counts accumulate across saves.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    db.disable(Echo.Stage.AFTER);
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    db.resetActions();
    CustomerService.onboard(new List<Account>{
        new Account(Name='Beta', AccountNumber='ac-2', Managed_Intake__c=true)
    });
    Assert.areEqual(2, db.count(Task.SObjectType));
} finally { db.stop(); }
```

### `disableCaching()`

Turn off the record cache. In-memory indexes remain available.

Turn off record caching for this session. Closing the scope restores the previous setting.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    db.disableCaching();
    Assert.isFalse(EchoCache.isEnabled());
} finally { db.stop(); }
```

**Apex**

```apex
Echo db = Echo.start();
try {
    db.disableAction('Welcome_Task');
    CustomerService.onboard(new List<Account>{
        new Account(Name='Acme', AccountNumber='ac-1', Managed_Intake__c=true)
    });
    Assert.areEqual(1, db.count(Task.SObjectType));
    db.resetActions();
    db.disable(Echo.ActionType.VALIDATION);
    CustomerService.onboard(new List<Account>{
        new Account(Name='Beta', AccountNumber='oops', Managed_Intake__c=true)
    });
    Assert.areEqual(3, db.count(Task.SObjectType));
} finally { db.stop(); }
```

## Mocks, assertions & tracing

**Since 3.6.2**

Mock external effects in memory, check action order and profile the same registered rules in a native test. Each example is independent. Use the included Account onboarding registrations.

### whenInserted(type) · setField(field, value)

Supply a field during before insert. The mock overwrites an existing value. Assert against the stored copy.

Apex · inside an @IsTest method

```apex
Echo db = Echo.start();
try {
    db.whenInserted(Account.SObjectType).setField('Phone', '123');
    db.insertRecords(new List<Account>{new Account(Name='Acme')});
    db.expect(Account.SObjectType).count(1).fieldEquals('Phone', '123');
} finally { db.stop(); }
```

### mockBeforeInsert(type, handler) · mockAction(type, operation, stage, handler)

Hooks run in registration order before registered actions in their stage. Use INSERT, UPDATE or DELETE with BEFORE or AFTER. Stage switches skip hooks. Registry filters apply only to registered actions. After hooks can reject or write related rows through ctx.store. A hook simulates effects you specify. Package code and native queries remain outside Echo.

Apex · separate test class

```apex
@IsTest
private class PackageSimulationTest {
    private class Stamp implements IEchoAction {
        public void execute(EchoContext ctx) {
            for (SObject row : ctx.newRecords)
                row.put('Description', ctx.operation);
        }
    }
    @IsTest static void simulate() {
        Echo db = Echo.start();
        try {
            db.mockBeforeInsert(Account.SObjectType, new Stamp());
            db.mockAction(Account.SObjectType, 'UPDATE', 'BEFORE', new Stamp());
            Account a = new Account(Name='Acme');
            db.insertRecords(new List<Account>{a});
            db.expect(Account.SObjectType).fieldEquals('Description','INSERT');
            db.updateRecords(new List<Account>{new Account(Id=a.Id, Name='Acme II')});
            db.expect(Account.SObjectType).fieldEquals('Description','UPDATE');
        } finally { db.stop(); }
    }
}
```

### expect(type) · count(n) · fieldEquals(field, value)

Count all stored records of this type. Field assertions require exactly one record.

Apex · inside an @IsTest method

```apex
Echo db = Echo.start();
try {
    db.insertRecords(new List<Account>{new Account(Name='Acme')});
    db.expect(Account.SObjectType).count(1).fieldEquals('Name','Acme');
    db.expect(Task.SObjectType).count(0);
} finally { db.stop(); }
```

### expectAction(name) · executedOnce() · neverExecuted() · count(n) · executedBefore(other)

Names are developer names. Count invocations per batch, including nested attempts and rejected writes. Order compares first occurrences. A failed or rolled-back write remains visible in history.

Apex · inside an @IsTest method

```apex
Echo db = Echo.start();
try {
    CustomerService.onboard(new List<Account>{
        new Account(Name='Acme', AccountNumber='ac- 42', Managed_Intake__c=true)
    });
    db.expectAction('Clean_Number').executedOnce().executedBefore('Review_Task');
    db.expectAction('Task_Note').count(2);
    db.expectAction('mock:Account:INSERT:BEFORE:1').neverExecuted();
} finally { db.stop(); }
```

### enableTracing() · enableTracing(level) · history.events · summary()

BASIC is the memory default. DETAILED adds inclusive CPU ms, SOQL, DML, selector reads, cache hits and changed field names by zero-based row for before insert/update. Nested events overlap their parents. Invoked actions report OK, REJECTED or FAILED. Production scope exclusions report BYPASSED before entry filtering and do not count as executions. OFF suppresses structured events. The trace() name list and budget counters still work.

Apex · inside an @IsTest method

```apex
Echo db = Echo.start();
try {
    db.enableTracing();
    CustomerService.onboard(new List<Account>{
        new Account(Name='Acme', AccountNumber='ac- 42', Managed_Intake__c=true)
    });
    Assert.areEqual(2, db.history.peakDepth);
    System.debug(db.history.events[0].changes);
    System.debug(db.history.summary());
    db.enableTracing(EchoTrace.Level.OFF);
} finally { db.stop(); }
```

### budget() · maxCpu · maxDepth · maxQueries · maxDml · maxLogicalReads · assertWithinBudget()

Arm the budget before the work, then explicitly verify it. CPU in milliseconds, SOQL and DML statements are measured since the first budget() call. Logical reads count Echo selector executions including cache hits. Depth uses the session peak. Stay inside one governor-limit scope. Memory sessions independently enforce zero real SOQL and DML.

Apex · inside an @IsTest method

```apex
Echo db = Echo.start();
try {
    db.budget().maxCpu(5000).maxDepth(2)
        .maxQueries(0).maxDml(0).maxLogicalReads(1);
    db.insertRecords(new List<Account>{new Account(Name='Acme')});
    EchoSelector.of('Account').over('Id,Name').executeQuery();
    db.assertWithinBudget();
} finally { db.stop(); }
```

### EchoTrace.start(level) · configure(level) · EchoBudget.verify() · stop()

Use in a native Apex test outside a memory session. Production has no active recorder. The native budget can include managed package governor consumption visible to the caller. Only Echo actions have event details.

Apex · inside an @IsTest method

```apex
EchoTrace log = EchoTrace.start(EchoTrace.Level.BASIC);
try {
    log.configure(EchoTrace.Level.DETAILED);
    EchoBudget budget = new EchoBudget(log);
    budget.maxDml(1);
    insert new Account(Name='Native example');
    budget.verify();
    System.debug(log.summary());
} finally { log.stop(); }
```

### history.evaluated · reused · entryReuses · preparationCpu · planningCpu · evaluationCpu

With DETAILED tracing, inspect validation totals. Evaluation counts final Boolean calls. Shared parent comparisons count saved row evaluations. Entry reuses count whole eligibility lists. Preparation includes shared reads and initial plans, planning includes subsequent configuration checks, and evaluation includes lazy reads. Timings are diagnostic and omit other engine work.

Apex · inside an @IsTest method

```apex
Echo db = Echo.start();
try {
    db.enableTracing(EchoTrace.Level.DETAILED);
    CustomerService.onboard(new List<Account>{
        new Account(Name='Acme', AccountNumber='ac- 42', Managed_Intake__c=true)
    });
    EchoTrace t = db.history;
    System.debug(new List<Integer>{t.evaluated,t.reused,t.entryReuses,
        t.preparationCpu,t.planningCpu,t.evaluationCpu});
} finally { db.stop(); }
```

## Test with personas

**Since 3.9**

A persona is an opt-in permission model for an Echo memory session. Set up one dataset, switch roles and exercise the same service. Existing tests can continue to use Echo.start() without configuring a persona.

### One Account, two roles

Paste this into an Apex test class. The test uses an ordinary Account and no demo fields. The assistant can edit the Account name and read the phone number. Only the advisor can update the number.

~~~apex
@IsTest static void phoneAccess() {
    Echo db = Echo.start();
    try {
        Account a = new Account(Name='Demo');
        db.insertRecords(new List<Account>{a});

        EchoPersona advisor = EchoPersona.named('Advisor')
            .allowRead('Account').allowUpdate('Account')
            .allowFields('Account','Name,Phone')
            .grantPermission('Manage_Customers');
        EchoPersona assistant = advisor.copy('Assistant')
            .denyFields('Account','Phone').allowReadFields('Account','Phone')
            .revokePermission('Manage_Customers');

        db.asPersona(advisor);
        Assert.isTrue(EchoStore.hasPermission('Manage_Customers'));
        EchoStore.current().updateRecords(new List<Account>{
            new Account(Id=a.Id,Phone='123')
        });

        db.asPersona(assistant);
        Assert.isFalse(EchoStore.hasPermission('Manage_Customers'));
        try {
            EchoStore.current().updateRecords(new List<Account>{
                new Account(Id=a.Id,Phone='456')
            });
            Assert.fail('Expected a field denial');
        } catch (EchoPersona.AccessDeniedException ex) {
            Assert.isTrue(ex.getMessage().contains('Account.Phone'));
        }
        Account visible = (Account)EchoSelector.of('Account').over('Id,Phone')
            .filter('Id = :key').bindParams(new Map<String,Object>{'key'=>a.Id})
            .setLimit(1).executeQuery();
        Assert.areEqual('123',visible.Phone);
        db.clearPersona();
    } finally { db.stop(); }
}
~~~

### Grant rules

Start with no access. Each object operation needs its own grant. Each supplied field also needs a grant for that operation. Id is available with object access. Delete checks the object alone. Use sparse update objects so that unrelated fields are left out.

~~~apex
EchoPersona intake = EchoPersona.named('Intake')
    .allowRead('Account').allowCreate('Account')
    .allowUpdate('Account').allowDelete('Account')
    .allowReadFields('Account','Name,Phone')
    .allowCreateFields('Account','Name')
    .allowUpdateFields('Account','Phone');
Assert.isTrue(intake.allows('INSERT','Account','Name'));
Assert.isFalse(intake.allows('UPDATE','Account','Name'));
~~~

- **allowFields** adds read, insert and update field grants together. **denyFields** removes all three grants for the named fields. A subsequent grant can restore access. Object grants remain independent.
- **asPersona** installs a snapshot. Mutating a builder has no effect until you activate it again. Each switch clears all Echo record cache entries, including lookup buckets and system projections. Switch outside writes. **clearPersona** restores normal memory behavior. **stop** ends the session and removes the simulation.
- **Selectors** require an explicit projection. User reads check projected fields, filter fields, supported ordering and traversed relationships. Grant access to both the lookup field and the related object and fields. Existing memory query restrictions apply. Explicit system reads and writes bypass simulated CRUD and FLS for that operation. Nested user operations perform their own checks.
- **Flow actions** use the persona for user-mode reads and writes. The two system choices require the corresponding simulated custom permission. Existing Flow action configuration errors remain EchoEngine.ConfigurationException. Registered validation uses a separate parent reader. Registry bypass permissions use the active persona.
- **Assertions** using db.findById, db.count or db.allRows inspect the fixture directly, regardless of permissions. Use a selector to test what the persona can read.

## Permission sets & overrides

**Since 3.9**

Use EchoStore.hasPermission in services that should honor simulated custom permissions. It delegates to FeatureManagement.checkPermission outside a persona session. Direct FeatureManagement calls always use the running Salesforce user.

~~~apex
EchoPersona rep = EchoPersona.named('Advisor').grantPermission('Manage_Customers');
Echo db = Echo.start();
try {
    db.asPersona(rep);
    Assert.isTrue(EchoStore.hasPermission('Manage_Customers'));
    db.asPersona(rep.copy('Assistant').revokePermission('Manage_Customers'));
    Assert.isFalse(EchoStore.hasPermission('Manage_Customers'));
} finally { db.stop(); }
~~~

### Compose permission sets

Use named() to start empty. Copy with a new label using copy(name), or retain the existing label using copy(). Both copies are independent.

~~~apex
EchoPersona advisor = EchoPersona.named('Advisor')
    .grantPermissionSet('Echo_System_With_Sharing')
    .grantPermissionSet('Echo_System_Without_Sharing')
    .grantPermission('Manage_Customers');
EchoPersona assistant = advisor.copy('Assistant')
    .revokePermissionSet('Echo_System_Without_Sharing');
Assert.isTrue(assistant.hasPermission('Echo_System_With_Sharing'));
Assert.isFalse(assistant.hasPermission('Echo_System_Without_Sharing'));
Assert.isTrue(assistant.hasPermission('Manage_Customers'));
Assert.isTrue(advisor.hasPermission('Echo_System_Without_Sharing'));
~~~

When loading multiple sets, prefer the bulk form. The factory and the equivalent builder use the same importer.

~~~apex
Set<String> names = new Set<String>{'Echo_System_With_Sharing','Echo_System_Without_Sharing'};
EchoPersona combined = EchoPersona.fromPermissionSets('Combined',names);
EchoPersona alternate = EchoPersona.named('Alternate').grantPermissionSets(names);
Assert.isTrue(combined.hasPermission('Echo_System_With_Sharing'));
Assert.isTrue(alternate.hasPermission('Echo_System_Without_Sharing'));
~~~

- Each set contributes independent grants. Removing one preserves fields, object permissions and custom permissions granted by another source. Repeated grants and removal of an absent set do nothing.
- denyFields and revokePermission explicitly suppress the corresponding grants across every source, including subsequently imported sets. A direct field grant or grantPermission restores the corresponding access. To remove only one source, use revokePermissionSet.
- Apply changes to the session with db.asPersona again. Copying, revoking, direct grants and activating a persona execute no setup queries. Adding a new set or reloading a removed one must happen before the session starts.
- Use exact API names. A failed bulk import leaves the persona unchanged. These methods read metadata without assigning permission sets to any Salesforce user.

### Import an explicit permission set snapshot

~~~apex
EchoPersona operatorRole = EchoPersona.fromPermissionSets(
    'Operator', new Set<String>{'Echo_System_With_Sharing'}
);
Assert.isTrue(operatorRole.hasPermission('Echo_System_With_Sharing'));
Echo db = Echo.start();
try {
    db.asPersona(operatorRole);
    Assert.isTrue(EchoStore.simulating());
    Assert.areEqual('SystemModeWithSharing',
        EchoActionAccess.resolve('SystemModeWithSharing'));
} finally { db.stop(); }
~~~

Import before Echo.start(). Each import of one or more new sets uses up to five setup queries and no DML. Pass exact local API names of regular permission sets. Import combines explicit object, field and custom permission grants. Field edit grants cover insert and update. Add any implicit or required fields missing from the metadata explicitly. A custom permission alone gives no CRUD access.

This is a test policy, not a reconstruction of a user's effective Salesforce permissions. Profiles, permission set groups, muting, licenses, record sharing, delegation and platform-specific restrictions are outside its scope. It does not change UserInfo, native Flow elements, formulas using Salesforce globals, direct FeatureManagement calls, raw SOQL or DML, previously returned records, or custom selector sources. Use EchoStore.hasPermission in services that need simulated permissions. Keep native integration tests for real access enforcement.

### Validate

Run these commands from the repository root in a development org. Both commands are dry runs. The lab checks ten security methods, ten persona methods and one overlap test. Its two temporary permission sets are only for dry runs. Do not assign them to users. The full suite includes the optional Account application.

~~~bash
bash scripts/validate-390.sh personal lab
bash scripts/validate-390.sh personal full
~~~

# Access & performance

## Execution context & permissions

**Since 3.8**

### Apex selectors and writes

Echo defaults to user mode for native reads and writes, including calls from a without sharing class. This checks object permissions, field access and sharing. Explicit system mode bypasses object and field permissions. The calling Apex sharing context governs system queries. Use a with sharing service when record visibility must be enforced.

Pass a readable Account ID to this example. The mode setters mutate the builder and return it for chaining. The last choice before executeQuery() wins. Use fresh builders for independent operations.

~~~apex
public with sharing class AccountReader {
    public static void inspect(Id accountId) {
        IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
            .filter('Id = :key')
            .bindParams(new Map<String,Object>{'key' => accountId});
        List<Account> visible = (List<Account>) q.executeQuery();
        List<Account> internalRows = (List<Account>) q.systemMode().executeQuery();
        List<Account> checkedAgain = (List<Account>) q.userMode().executeQuery();
    }
}
~~~

EchoStore.current() and EchoStore.userMode() use user-mode writes on the platform. Keep system writes inside a trusted service. Run this example in a test method with Account create and edit access.

~~~apex
Account a = new Account(Name='Echo sample');
EchoStore.current().insertRecords(new List<Account>{a});
a.Name = 'Updated by user';
EchoStore.userMode().updateRecords(new List<Account>{a});
EchoStore.systemMode().deleteRecords(new List<Account>{a});
~~~

During an Echo.start() session both store accessors target the memory provider. With a persona active, user operations check simulated grants. Explicit system operations bypass simulated object and field checks for that call. Use native tests with restricted users to verify real Salesforce permissions and sharing. Implement both mode setters if you supply your own IEchoSelector implementation.

### What happens when a system read asks for more fields?

For eligible ID queries, Echo can reuse a positive user result for the same actor and store. Every requested ID must be present. Additional system fields stay in a separate projection. An unknown ID, a cached miss or a lookup query causes the system read to bypass this optimization.

~~~apex
// In a native test, use an existing readable Account.
Id key = accountId;
Map<String,Object> args = new Map<String,Object>{'key' => key};
EchoCache.clear();
EchoCache.resetStats();
IEchoSelector basic = EchoSelector.of('Account').over('Id,Name')
    .filter('Id = :key').bindParams(args);
basic.executeQuery();
IEchoSelector more = EchoSelector.of('Account').over('Id,Name,Phone')
    .filter('Id = :key').bindParams(args).systemMode();
more.executeQuery(); // Fill the system projection.
more.executeQuery(); // Reuse it.
basic.executeQuery(); // Still requests only Id and Name.
EchoCache.Stats stats = EchoCache.stats();
System.debug(stats.systemFills);
System.debug(stats.systemColumnsFetched);
System.debug(stats.systemHits);
System.debug(stats.systemBypasses);
~~~

Eviction removes both projections. Echo writes invalidate cached data. After external changes that Echo cannot observe, clear the cache before reading again. Raw SOQL always goes directly to Salesforce.

### Flow Builder · Execution Context

Open Get Records, Create Records, Update Records, Delete Records or Update Triggering Records in the Echo category. Choose Execution Context on each action, including actions in native subflows. Changing the Flow’s own run mode does not change this input. The setting governs that action only. It does not filter recordsIn or recordsPrior.

UserMode is the default for an omitted or blank executionMode. Assign Echo_Flow_Actions for invocable Apex access and grant the necessary object, field and record access separately.

SystemModeWithSharing requires Echo_System_With_Sharing. It bypasses object and field permissions while retaining record sharing for reads. For example, a rep can read a protected field on a visible Contact.

SystemModeWithoutSharing requires Echo_System_Without_Sharing. It also bypasses record sharing. A private Contact can be returned. Each permission set grants its own custom permission. Only assign the required one to trusted running users because it can authorize elevated actions outside the intended Flow too.

Examples of action inputs in Apex. Set the normal record inputs before calling run. EchoActionAccess.normalize checks the value. EchoActionAccess.resolve also checks the running user’s grant and throws if missing.

~~~apex
EchoGetRecords.Request readReq = new EchoGetRecords.Request();
readReq.executionMode = EchoActionAccess.normalize(null);
Assert.areEqual('UserMode', readReq.executionMode);
EchoCreateRecords.Request createReq = new EchoCreateRecords.Request();
createReq.executionMode = EchoActionAccess.USER_MODE;
EchoUpdateRecords.Request editReq = new EchoUpdateRecords.Request();
editReq.executionMode = EchoActionAccess.SYSTEM_WITH_SHARING;
EchoDeleteRecords.Request deleteReq = new EchoDeleteRecords.Request();
deleteReq.executionMode = EchoActionAccess.SYSTEM_WITHOUT_SHARING;
EchoBeforeSave.Request beforeReq = new EchoBeforeSave.Request();
beforeReq.executionMode = EchoActionAccess.resolve('UserMode');
~~~

Invalid values, missing grants and inconsistent modes within a batch fail. Update Triggering Records accepts one registered batch and changes selected fields on the ordered trigger rows without another save. Both system choices bypass object and field permission checks there. Neither performs a new record lookup.

Why choose explicitly? In our private Contact lab, native Get Records in system mode without sharing returned two Contacts. The inherited-sharing invocable returned one at both Apex API 65 and 68. Echo therefore gives each action its own setting.

### Registered validation and private parents

For native registered validation rules and their entry conditions, the engine loads parent data in system mode without sharing. Its private cache lasts for one validation dispatch. These records never populate the ordinary selector cache. Direct formula evaluations and ordinary action entry conditions retain their normal access checks.

For example, a Contact rule can reject a save when Account.Rating is Hot. A user who cannot read the Account still sees the configured error. Use a neutral message such as “This contact requires review.” Even a rejection can reveal something about the parent.

### Validate a checkout without installing it

From the repository or full project, replace personal with the alias of your test org. The lab includes API 67 callers. The full run includes the optional Account application.

~~~bash
bash scripts/validate-390.sh personal lab
bash scripts/validate-390.sh personal full
~~~

## Transaction cache · EchoCache

**Since 3.5**

Transaction-local cache for complete reads by Id or one direct reference. It starts enabled. Use a single Id equality bind or Set<Id> IN bind with an explicit field list.

### `prefetch(kind, ids, fields)`

Schema.SObjectType, Set<Id> and Set<String>. Warms IDs through the selector. A later request can enrich missing fields.

The first selector request after prefetch should reuse the loaded Account.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    EchoCache.resetStats();
    EchoCache.prefetch(Account.SObjectType,new Set<Id>{a.Id},new Set<String>{'Name'});
    q.executeQuery();
    Assert.areEqual(1,EchoCache.stats().hits);
} finally { db.stop(); }
```

### `clear()`

Discards record entries and related groups. Does not reset cumulative counters.

Clearing removes entries without resetting the fetch counter.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    EchoCache.resetStats();
    q.executeQuery();
    EchoCache.clear();
    Assert.areEqual(0,EchoCache.stats().cachedRecords);
    Assert.areEqual(1,EchoCache.stats().fetches);
} finally { db.stop(); }
```

### `invalidate(Set<Id>) / invalidate(Schema.SObjectType)`

Evicts selected ID entries and clears related groups to account for moves between parents.

Evict a single key, load it again, and then evict the entire type.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    q.executeQuery();
    EchoCache.invalidate(new Set<Id>{a.Id});
    Assert.areEqual(0,EchoCache.stats().cachedRecords);
    q.executeQuery();
    EchoCache.invalidate(Account.SObjectType);
    Assert.areEqual(0,EchoCache.stats().cachedRecords);
} finally { db.stop(); }
```

### `setEnabled(Boolean) / isEnabled()`

Changing the setting clears entries. Save and restore the old setting in finally.

Restore the original setting after a temporary bypass.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    Boolean previous = EchoCache.isEnabled();
    try {
        EchoCache.setEnabled(false);
        q.executeQuery();
        Assert.isFalse(EchoCache.isEnabled());
    } finally { EchoCache.setEnabled(previous); }
} finally { db.stop(); }
```

### `stats() / resetStats()`

Read a Stats snapshot or reset counters without evicting records. A request can cover many IDs.

Reset statistics after warming the cache. The next read is a hit.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    q.executeQuery();
    EchoCache.resetStats();
    q.executeQuery();
    EchoCache.Stats report = EchoCache.stats();
    Assert.areEqual(1,report.hits);
    Assert.areEqual(0,report.fetches);
} finally { db.stop(); }
```

### `tryRead(api, projection, conditions, binds, forceRead)`

EchoSelector integration hook. Null requests ordinary execution. An empty list is a valid result.

Integration hook for selector authors. A supported key produces a list. A Name predicate requests fallback via null.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    List<SObject> rows = EchoCache.tryRead('Account','Id,Name',
        new List<String>{'Id = :key'},new Map<String,Object>{'key'=>a.Id},false);
    Assert.areEqual(1,rows.size());
    Assert.isNull(EchoCache.tryRead('Account','Id,Name',
        new List<String>{'Name = :term'},new Map<String,Object>{'term'=>'Acme'},false));
} finally { db.stop(); }
```

**Apex**

```apex
// accountIds is a Set<Id> in the current provider.
EchoCache.clear();
EchoCache.resetStats();
EchoCache.prefetch(Account.SObjectType, accountIds,
    new Set<String>{'Name'});
List<Account> rows = (List<Account>)EchoSelector.of('Account')
    .over('Id,Name').filter('Id IN :ids')
    .bindParams(new Map<String,Object>{'ids'=>accountIds})
    .executeQuery();
System.debug(EchoCache.stats().hits);
```

### `Membership`

Related groups store complete results per object, lookup and exact field set. Column order does not matter. Empty groups are cached too. New parent IDs fetch only missing groups.

### `Bypass`

Sorting, limits, extra predicates and injected sources bypass this cache. Unsupported fields include calculated, encrypted and large text over 4,000 characters.

### `Retention`

Up to 1,000 combined ID entries and child rows, 1,000 related groups and 40 requested fields including Id. The 65% heap guard cannot guarantee a large query will fit.

### `Freshness`

Provider and actor changes, observed DML statement count changes, trigger boundaries and managed writes invalidate data. Clear explicitly when other code may have changed what a selector should see.

### `Isolation`

Returned records are detached. Save changes through the provider. A memory index can still accelerate a read when the record cache is off.

## Read metrics & indexes

**Since 3.6**

Separate cache reuse from in-memory index use. Reset counters just before the workload. A cached result can bypass the memory selector entirely.

### `requests / hits / misses / bypasses`

Attempts reaching tryRead, complete reuse, loads needed and fallbacks. Selectors skipping tryRead do not increment its counters.

Compare two identical calls. The second should hit the warm cache.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    EchoCache.resetStats();
    q.executeQuery();
    q.executeQuery();
    EchoCache.Stats s = EchoCache.stats();
    System.debug(new List<Integer>{s.requests,s.hits,s.misses,s.bypasses});
} finally { db.stop(); }
```

### `fetches / loadedIds`

Underlying cache fetches and requested missing keys. Keys can include absent records.

A cold single-ID read fetches one key.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    EchoCache.resetStats();
    q.executeQuery();
    EchoCache.Stats s = EchoCache.stats();
    Assert.areEqual(1,s.fetches);
    Assert.areEqual(1,s.loadedIds);
} finally { db.stop(); }
```

### `cachedRecords / negativeRecords / invalidations`

Current positive and negative ID counts and cumulative invalidations that evicted data.

Inspect positive and negative entries, then check eviction.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    EchoCache.resetStats();
    q.executeQuery();
    EchoCache.Stats s = EchoCache.stats();
    Assert.areEqual(1,s.cachedRecords);
    Assert.areEqual(0,s.negativeRecords);
    EchoCache.clear();
    Assert.areEqual(1,EchoCache.stats().invalidations);
} finally { db.stop(); }
```

### `relatedHits / relatedFetches`

Complete group reuse and underlying group fetches.

Two reads of one related collection should produce one fetch and one hit.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    db.insertRecords(new List<Contact>{new Contact(AccountId=a.Id,LastName='Smith')});
    IEchoSelector byParent = EchoSelector.of('Contact').over('Id,LastName')
        .filter('AccountId = :pid').bindParams(new Map<String,Object>{'pid'=>a.Id});
    EchoCache.resetStats();
    byParent.executeQuery();
    byParent.executeQuery();
    EchoCache.Stats s = EchoCache.stats();
    Assert.areEqual(1,s.relatedFetches);
    Assert.areEqual(1,s.relatedHits);
} finally { db.stop(); }
```

### `relatedKeys / relatedRows`

Current group count including empty groups and retained child count.

One Account group retains one Contact.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    db.insertRecords(new List<Contact>{new Contact(AccountId=a.Id,LastName='Smith')});
    IEchoSelector byParent = EchoSelector.of('Contact').over('Id,LastName')
        .filter('AccountId = :pid').bindParams(new Map<String,Object>{'pid'=>a.Id});
    EchoCache.resetStats();
    byParent.executeQuery();
    byParent.executeQuery();
    EchoCache.Stats s = EchoCache.stats();
    Assert.areEqual(1,s.relatedKeys);
    Assert.areEqual(1,s.relatedRows);
} finally { db.stop(); }
```

### `db.indexBuilds / db.scannedRows`

Lazy index constructions and rows scanned for index builds or full scans. Direct ID reads use the map. At most eight lookup indexes are kept before reset.

The first relationship read builds the index over one Account and one Contact.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    db.insertRecords(new List<Contact>{new Contact(AccountId=a.Id,LastName='Smith')});
    IEchoSelector byParent = EchoSelector.of('Contact').over('Id,LastName')
        .filter('AccountId = :pid').bindParams(new Map<String,Object>{'pid'=>a.Id});
    EchoCache.resetStats();
    byParent.executeQuery();
    byParent.executeQuery();
    Assert.areEqual(1,db.indexBuilds);
    Assert.areEqual(2,db.scannedRows);
} finally { db.stop(); }
```

### `db.candidateRows / db.returnedRows`

Candidates examined and results projected by the memory selector. These exclude answers served directly by EchoCache.

Read one Account directly by key. Only one candidate reaches projection.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    db.resetReadStats();
    q.withoutCache().executeQuery();
    Assert.areEqual(1,db.candidateRows);
    Assert.areEqual(1,db.returnedRows);
} finally { db.stop(); }
```

### `db.resetReadStats()`

Zero the four memory counters. Writes and rollback invalidate lookup indexes.

A counter reset does not delete the Account.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    q.withoutCache().executeQuery();
    db.resetReadStats();
    Assert.areEqual(0,db.returnedRows);
    Assert.areEqual(1,db.count(Account.SObjectType));
} finally { db.stop(); }
```

**Apex**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Index test');
    db.insertRecords(new List<Account>{a});
    db.resetReadStats();
    List<Account> result = (List<Account>)EchoSelector.of('Account')
        .over('Id,Name').filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id})
        .withoutCache().executeQuery();
    Assert.areEqual(1, result.size());
    Assert.areEqual(0, db.scannedRows);
} finally { db.stop(); }
```

# Operate & troubleshoot

## Registry health

**Since 3.6.3**

Open **Echo Registry → Run Health Check** with **Echo Registry Admin**. The report scans saved actions on all objects. Unsaved drafts are excluded. Fix active errors first, rerun the check, then verify every Flow marked **Review** in Flow Builder. Confirm it is active and accepts the expected record collections. An empty registry passes with zero checked actions.

A repeat order is a warning only when active registrations share an object, operation and stage. Account before insert and Task before insert can both start at 10. Names break ties. Invalid inactive actions produce warnings. The scan compiles expressions and resolves Apex types without instantiating handlers. It does not verify trigger wiring, Flow existence or activation, handler interfaces, bypass permissions or runtime record access.

### EchoHealth.check()

Use this from trusted Apex or a deployment check. The UI endpoint checks the custom permission separately.

```apex
EchoHealth.Report report = EchoHealth.check();
System.debug(report.checked);
for (EchoHealth.Finding finding : report.findings) {
    System.debug(finding.name + ' ' + finding.route + ' ' + finding.status + ' ' + finding.message);
}
System.debug(report.warnings);
Assert.isTrue(report.errors.isEmpty(), String.join(report.errors, '\n'));
```

### EchoAdmin.registryHealth()

The registry calls this permission-protected endpoint. The JSON contains the same report. No additional permission set is needed.

```apex
String payload = EchoAdmin.registryHealth();
System.debug(JSON.deserializeUntyped(payload));
```

### Get Records diagnostics

Check the target object and API name first. A field missing from Describe can be absent or hidden in that context. When a token is available, Echo distinguishes read access, filterability, sortability and unsupported types. Use the complete package prefix for namespaced fields. Filters allow three single-target parent relationships. Sorting uses direct fields only. Get Records checks read access to selected fields and lookup keys before reading, in both providers.

## Errors & troubleshooting

Start with the first failed action in db.trace() and check the object, event, stage and entry condition. A failed eligibility check may occur before the action appears in the trace.

### `Echo.RejectedException`

A registered validation or action added errors. Check the message, stored row counts and related records after rollback.

Catch a rejected write and verify atomic rollback.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    try {
        CustomerService.onboard(new List<Account>{new Account(
            Name='Acme', AccountNumber='bad', Managed_Intake__c=true)});
        Assert.fail('Expected rejection');
    } catch (Echo.RejectedException ex) {
        Assert.areEqual('Use AC- followed by digits.',ex.getMessage());
        Assert.areEqual(0,db.count(Account.SObjectType));
    }
} finally { db.stop(); }
```

### `Echo.MemoryException`

Check the active scope, duplicate IDs, mixed object types, unsupported filters and invalid sort fields.

A second session cannot start until the first is closed.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    try {
        Echo.start();
        Assert.fail('Expected nested session error');
    } catch (Echo.MemoryException ex) {
        Assert.areEqual('Already started',ex.getMessage());
    }
} finally { db.stop(); }
```

### `Unexpected native trigger in memory`

Raw DML reached a framework trigger inside a memory session. Replace the write with EchoStore.current() or ctx.store.

Replace an inline insert with the provider boundary.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    EchoStore.current().insertRecords(new List<Account>{new Account(Name='Acme')});
    Assert.areEqual(1,db.count(Account.SObjectType));
} finally { db.stop(); }
```

### `Unexpected SOQL or DML`

Find direct queries, native Flow record operations or third-party actions. Check that start and stop share a limit context.

Replace inline SOQL with a bound selector and verify the counters.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    EchoCache.setEnabled(true);
    IEchoSelector q = EchoSelector.of('Account').over('Id,Name')
        .filter('Id = :key')
        .bindParams(new Map<String,Object>{'key'=>a.Id});
    q.executeQuery();
    db.assertNoDatabaseAccess();
} finally { db.stop(); }
```

### `Missing or inaccessible parent`

Seed the referenced parent in memory. In a native test check the lookup and the current user’s access.

Point the Contact at a stored Account before checking its parent.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme');
    db.insertRecords(new List<Account>{a});
    Contact c = new Contact(AccountId=a.Id,LastName='Lee');
    Assert.isTrue(EchoFormula.plan('Contact','INSERT','Account.Name = "Acme"')
        .evaluateRows(new List<SObject>{c},null)[0]);
} finally { db.stop(); }
```

### `No Flow changes`

Check the active Flow API name, collection types, all input rows in order and the list of writable fields. A returned Flow variable is ignored.

Check the saved copy after the before Flow and Apex normalization.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    Assert.areEqual('AC-42',db.findById(a.Id).get('AccountNumber'));
} finally { db.stop(); }
```

### `Duplicate Tasks`

Look for a second dispatcher, a native automation performing the same work, or a duplicate active registration.

Inspect the execution trace when either Task appears twice.

**Apex · inside an @IsTest method**

```apex
Echo db = Echo.start();
try {
    Account a = new Account(Name='Acme', AccountNumber='ac- 42',
        Managed_Intake__c=true);
    CustomerService.onboard(new List<Account>{a});
    System.debug(db.trace());
    Assert.areEqual(2,CustomerService.tasksFor(new Set<Id>{a.Id}).size());
} finally { db.stop(); }
```

### `Automation depth exceeded`

Inspect recursive writes and add an entry condition that stops repeated updates. Do not rely on the depth guard as business logic.

Example gate for an Account UPDATE action that writes related rows. Check only a real transition into managed intake.

**Boolean formula**

```text
AND(ISCHANGED(Managed_Intake__c), Managed_Intake__c)
```

**Apex**

```apex
Echo db = Echo.start();
try {
    try {
        CustomerService.onboard(new List<Account>{
            new Account(Name='Acme', AccountNumber='oops',
                        Managed_Intake__c=true)
        });
        Assert.fail('Expected a rejected Account');
    } catch (Echo.RejectedException ex) {
        Assert.areEqual('Use AC- followed by digits.', ex.getMessage());
        Assert.areEqual(0, db.count(Account.SObjectType));
        Assert.areEqual(0, db.count(Task.SObjectType));
    }
} finally { db.stop(); }
```

## Package map

The framework lives in force-app. The optional Account intake application lives in examples/account-intake. Deploy either directory explicitly, with Echo installed first.

### `Dispatch`

EchoEngine, EchoAutomation, EchoContext, IEchoAction, EchoAction__mdt, EchoFormula, EchoParents, EchoValidator and EchoTrace.

### `Persistence`

EchoStore, IEchoStore, AbstractEchoSelector, IEchoSelector, EchoSelector, EchoSelectorSource, EchoDescribe, EchoCache.

### `Flow`

EchoActionAccess, EchoFlow, EchoBeforeSave, EchoGetRecords, EchoRecordFilter, EchoCreateRecords, EchoUpdateRecords, EchoDeleteRecords. EchoRead and EchoWrite are Apex helpers. Echo_Flow_Actions grants access to the five invocable classes.

### `Administration`

EchoHealth, EchoAdmin, echoConsole, echoExecutionMode, echoWriteEditor, echoBeforeEditor, echoGetEditor, echoFieldSearch, registry tab, custom permissions and admin permission sets.

### `Test support`

Echo, EchoPersona, EchoMemorySource, EchoBudget, EchoMocks and EchoExpect are test-only. Keep test classes with their fixtures or replace the fixtures and adapt the tests together.

### `Example wiring`

AccountAutomation and TaskAutomation. Provide a trigger for each object you adopt.

### `Example business logic`

CustomerService, AccountSelector, IntakeNormalize, IntakeReview, IntakeTaskNote, two Intake Flows, six registrations, Account.Managed_Intake__c and Echo_Intake_User (checkbox access only).

### `Included checks`

Framework tests include EchoAutomationTest, EchoPersonaTest, EchoAccessTest, EchoCoreTest, EchoHealthTest, EchoActionsTest, EchoCacheTest, EchoFilterTest, EchoReleaseTest, EchoIndexTest and EchoSelectorSourceTest. EchoMemoryTest and EchoNativeTest belong to the optional demo. Optional benchmark classes are packaged separately under benchmarks/.
