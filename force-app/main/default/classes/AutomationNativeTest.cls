@IsTest
private class AutomationNativeTest {
    @TestSetup static void grantAccess() {
        List<PermissionSet> sets = [SELECT Id FROM PermissionSet WHERE Name IN
            ('Automation_Intake_User','Automation_Registry_Admin')];
        Set<Id> existing = new Set<Id>();
        for (PermissionSetAssignment grantRow : [SELECT PermissionSetId FROM PermissionSetAssignment
                WHERE AssigneeId = :UserInfo.getUserId()]) existing.add(grantRow.PermissionSetId);
        List<PermissionSetAssignment> missing = new List<PermissionSetAssignment>();
        for (PermissionSet ps : sets) if (!existing.contains(ps.Id)) {
            missing.add(new PermissionSetAssignment(AssigneeId=UserInfo.getUserId(),PermissionSetId=ps.Id));
        }
        if (!missing.isEmpty()) insert missing;
    }

    @IsTest static void nativeAndMemoryDispatchOnce() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            Account draft = new Account(Name='Acme',AccountNumber='ac- 42',Managed_Intake__c=true);
            InMemoryDatabase db = InMemoryDatabase.start();
            List<String> expectedTrace;
            String num;
            Set<String> subjects = new Set<String>();
            try {
                CustomerService.onboard(new List<Account>{draft});
                num = (String)db.findById(draft.Id).get('AccountNumber');
                for (Task t : CustomerService.tasksFor(new Set<Id>{draft.Id})) subjects.add(t.Subject);
                expectedTrace = db.trace();
            } finally { db.stop(); }
            AutomationEngine.trace.clear();
            Account actual = new Account(Name='Acme',AccountNumber='ac- 42',Managed_Intake__c=true);
            CustomerService.onboard(new List<Account>{actual});
            Assert.areEqual(expectedTrace,AutomationEngine.trace);
            Assert.areEqual(7,AutomationEngine.trace.size());
            Account persisted = [SELECT AccountNumber FROM Account WHERE Id=:actual.Id];
            Assert.areEqual(num,persisted.AccountNumber);
            List<Task> tasks = CustomerService.tasksFor(new Set<Id>{actual.Id});
            Assert.areEqual(2,tasks.size());
            for (Task t : tasks) {
                Assert.isTrue(subjects.remove(t.Subject));
                Assert.areEqual('Account onboarding',t.Description);
            }
            Assert.isTrue(subjects.isEmpty());
        }
    }

    @IsTest static void directInsertAlsoValidates() {
        Account a = new Account(Name='Invalid',AccountNumber='bad',Managed_Intake__c=true);
        Database.SaveResult result = Database.insert(a,false);
        Assert.isFalse(result.isSuccess());
        Assert.areEqual('Use AC- followed by digits.',result.getErrors()[0].getMessage());
        Assert.areEqual(3,AutomationEngine.trace.size());
    }

    @IsTest static void plainAccountIsUnaffected() {
        Account a = new Account(Name='Regular');
        insert a;
        Assert.isTrue(AutomationEngine.trace.isEmpty());
        Assert.areEqual(0,[SELECT COUNT() FROM Task WHERE WhatId=:a.Id]);
    }

    @IsTest static void validateAdminDrafts() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            List<AutomationAction__mdt> actions = AutomationAdmin.listActions();
            Assert.isTrue(actions.size() >= 6);
            for (AutomationAction__mdt a : actions) {
                Assert.isTrue(AutomationAdmin.validateDraft(JSON.serialize(a)).contains('passed'));
            }
            try {
                AutomationAdmin.validateDraft('{"ObjectName__c":"Account"}');
                Assert.fail('Invalid draft was accepted');
            } catch (AuraHandledException expected) {
                Assert.isNotNull(expected);
            }
        }
    }
}
