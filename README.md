# Apex Echo 3.9.0

[Developer guide](https://ammyt.github.io/apex-echo/) · [Interactive example](https://ammyt.github.io/apex-echo/#example) · [Benchmarks](https://ammyt.github.io/apex-echo/#benchmarks) · [API](https://ammyt.github.io/apex-echo/#api)

Test the same registered Apex actions, validation rules and autolaunched Flows in a memory session or through Salesforce triggers. Use the same service in both environments and choose which registered actions to run in each test.

## New in 3.9 · Personas

Test the same service with different object, field and custom permissions in one memory session. Copy a persona, remove a permission set and check whether an update is rejected. Import explicit grants before starting a session. Switching personas clears the record cache and preserves the test dataset.

[Try the interactive example](https://ammyt.github.io/apex-echo/#persona-preview) · [Read the persona guide](docs/personas.md)

Personas are opt-in. Use native tests for record sharing, delegation and real user identity.

## Choosing an execution context

Native selectors and store writes default to user mode. Use `.systemMode()` explicitly in trusted Apex. System queries follow the Apex sharing context. Echo stores additional system fields separately from user results. In memory, both modes use the selected store. Verify real permissions in a native test.

In Flow Builder, set **Execution Context** on each Echo action. Leave **User Mode** selected for the demo. System actions require the corresponding custom permission for the running user, even inside a system Flow. Grant these permissions only to trusted users. See the [interactive preview](https://ammyt.github.io/apex-echo/#access-preview) and [code examples](docs/api.md#execution-context-and-permissions).

Registered native validation can read private parents. Write error messages that do not disclose protected values.

## Install Echo

Run from the project root and replace `my-dev-org` with your development org alias. The commands assign both builder and admin access to the CLI user. Assign each role separately for your team.

```bash
sf project deploy start -d force-app -o my-dev-org --wait 30
sf org assign permset -n Echo_Flow_Actions -o my-dev-org
sf org assign permset -n Echo_Registry_Admin -o my-dev-org
```

The framework lives in `force-app/`. Its manifest is `manifest/package.xml`. It includes the registry definition, editor, actions and test utilities. It ships without business registrations, object triggers or Flows. To wire your own object, call `EchoEngine.fromTrigger();` from its Apex trigger and register actions in Echo Registry. In a new registry use New action or New rule and enter the Object API name.

| Permission set | Purpose |
| --- | --- |
| Echo_Bypass_Automation | Allows explicit production scopes for registered Flows and Apex. |
| Echo_Bypass_Validation | Additional permission required for registered validation bypasses. |
| Echo_Flow_Actions | Grants Apex access to all five Echo Flow actions. No business fields or registry administration. |
| Echo_System_With_Sharing | Optional. Allows system actions that respect record sharing and bypass object and field permissions. |
| Echo_System_Without_Sharing | Optional. Allows system actions that also bypass record sharing. |
| Echo_Registry_Admin | Opens the registry, reviews drafts and exports XML. |
| Echo_Registry_Deployer | Adds direct deployment to registry admin access. Salesforce deployment permissions also apply. |

### Scoped production bypasses

Trusted import code can skip the intake demo’s welcome Flow for one operation. Close scopes in reverse order in finally. The permission sets alone skip nothing. Native platform automation continues to run.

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

See [production bypasses](https://ammyt.github.io/apex-echo/#production-bypasses) for object filters, nested scopes and permission checks.

Run framework tests independently.

```bash
sf apex run test -o my-dev-org --class-names EchoAutomationTest --class-names EchoPersonaTest --class-names EchoAccessTest --class-names EchoCoreTest --class-names EchoHealthTest --class-names EchoReleaseTest --class-names EchoIndexTest --class-names EchoCacheTest --class-names EchoFilterTest --class-names EchoActionsTest --class-names EchoSelectorSourceTest --result-format human --code-coverage --wait 30
```

## Optional Account intake demo

Use the full project in a development org. After installing Echo, deploy `examples/account-intake/` or use `manifest/account-intake.xml`. This adds two active object triggers, two autolaunched Flows, six registrations, the Account checkbox, business classes and demo tests. In the full project, always select a directory or manifest explicitly to control scope.

```bash
sf project deploy start -d examples/account-intake -o my-dev-org --wait 30
sf org assign permset -n Echo_Intake_User -o my-dev-org
sf apex run test -o my-dev-org --class-names EchoMemoryTest --class-names EchoNativeTest --result-format human --wait 30
```

`Echo_Intake_User` grants read and edit access only to `Account.Managed_Intake__c`. Demo users also need `Echo_Flow_Actions` and appropriate Account and Task access. For the editor, add `Echo_Registry_Admin`. Deploying the framework alone leaves previously installed demo metadata unchanged.

## Try it

Add this method to an Apex test class in the supplied project.

```apex
@IsTest static void reviewWithoutWelcome() {
    Echo db = Echo.start();
    try {
        db.disableAction('Welcome_Task');
        Account a = new Account(Name='Acme', AccountNumber='ac- 42',
            Managed_Intake__c=true);
        CustomerService.onboard(new List<Account>{a});
        Assert.areEqual('AC-42', db.findById(a.Id).get('AccountNumber'));
        Assert.areEqual(1, db.count(Task.SObjectType));
        db.assertNoDatabaseAccess();
    } finally { db.stop(); }
}
```

Echo is a test-only implementation of IEchoStore. In production, call `EchoStore.current()` from services and ctx.store from actions. Use `EchoSelector.of('Account').over('Id,Name')` to read through the selected store. AccountAutomation and TaskAutomation invoke `EchoEngine.fromTrigger()` once per trigger phase. The memory store invokes the engine directly.

Use `db.disable(Echo.ActionType.FLOW)` for all registered Flows, `db.disable(Echo.Stage.AFTER)` for an entire stage, `db.disable(Echo.ActionType.FLOW, Echo.Stage.AFTER)` for after-save Flows only, or `db.enableOnly(new Set<String>{'Normalize_Number'})` for an allowlist. Call `db.resetActions()` to restore the normal action selection in that session. Catch `Echo.RejectedException` for failed validations and `Echo.MemoryException` for invalid memory operations. Native access from raw SOQL, DML or Flow elements bypasses the selected store.

## Build and administer

Open Echo Registry in the App Launcher. The drawer displays the registration under EchoAction__mdt. The Echo_Registry_Admin permission set grants management access. Direct deployment also requires Echo_Registry_Deployer. Exporting XML lets you keep the registration under version control.

Choose an autolaunched Flow, expose recordsIn as a typed input collection, and use the Echo category in Flow Builder. Before save, apply selected fields with Echo - Update Triggering Records. Use Echo - Get Records and Echo - Create, Update or Delete Records for data access. For Apex actions implement IEchoAction.execute(EchoContext ctx).

The two Intake Flows, AccountSelector, CustomerService, IntakeNormalize, IntakeReview, IntakeTaskNote, six registrations, the Account checkbox and the two native triggers demonstrate Account intake. Adapt the example and its tests together.

See [the API guide](docs/api.md) for the full reference and examples. The optional benchmarks live outside force-app and require separate deployment. Run them in an isolated development org with Developer Console closed and no verbose trace flags. The validation and cache matrix benchmarks require the Account trigger in the demo.

```bash
sf project deploy start --metadata-dir benchmarks/cache35/metadata --single-package -o my-dev-org --wait 20
sf project deploy start --metadata-dir benchmarks/cache36/metadata --single-package -o my-dev-org --wait 20
python3 benchmarks/cache35/run.py -o my-dev-org --runs 3 --output benchmark-results/matrix
python3 benchmarks/cache36/run.py -o my-dev-org --runs 3 --output benchmark-results/lookup
```

## 3.6.3 registry diagnostics

Open **Echo Registry → Run Health Check**. The existing Echo Registry Admin permission set covers this screen. The panel checks deployed registrations and separates errors, warnings and manual Flow reviews. See the [API examples](docs/api.md#registry-health).

Run the same check in CI after deployment. Active errors fail the assertion. Warnings and manual reviews remain visible in the report.

```bash
sf apex run --file scripts/apex/echo-health.apex -o my-dev-org
```

Use a new checkpoint directory for performance testing. Install the demo before running the native validation benchmark.

```bash
python3 benchmarks/validation362/run.py -o my-dev-org --deploy --all --runs 3 --output benchmark-results/validation363
```

The published results are for 3.6.2. Report measurements for newer versions separately.
