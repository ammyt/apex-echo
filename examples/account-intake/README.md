## Optional Account intake demo

Use the full project in a development org. After installing Echo, deploy `examples/account-intake/` or use `manifest/account-intake.xml`. This adds two active object triggers, two autolaunched Flows, six registrations, the Account checkbox, business classes and demo tests. In the full project, always select a directory or manifest explicitly to control scope.

```bash
sf project deploy start -d examples/account-intake -o my-dev-org --wait 30
sf org assign permset -n Echo_Intake_User -o my-dev-org
sf apex run test -o my-dev-org --class-names EchoMemoryTest --class-names EchoNativeTest --result-format human --wait 30
```

`Echo_Intake_User` grants read and edit access only to `Account.Managed_Intake__c`. Demo users also need `Echo_Flow_Actions` and appropriate Account and Task access. For the editor, add `Echo_Registry_Admin`. Deploying the framework alone leaves previously installed demo metadata unchanged.
