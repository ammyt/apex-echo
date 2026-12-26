# Echo 3.9 · Testing with personas

A persona is an opt-in permission model for an Echo memory session. Set up one dataset, switch roles and exercise the same service. Existing tests can continue to use Echo.start() without configuring a persona.

## One Account, two roles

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

## Grant rules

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

## Compose permission sets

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

## Import an explicit permission set snapshot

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

## Validate

Run these commands from the repository root in a development org. Both commands are dry runs. The lab checks ten security methods, ten persona methods and one overlap test. Its two temporary permission sets are only for dry runs. Do not assign them to users. The full suite includes the optional Account application.

~~~bash
bash scripts/validate-390.sh personal lab
bash scripts/validate-390.sh personal full
~~~
