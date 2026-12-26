@IsTest
private class EchoAutomationTest {
    @TestSetup static void grantAccess() {
        Set<Id> assigned = new Set<Id>();
        for (PermissionSetAssignment row : [SELECT PermissionSetId FROM PermissionSetAssignment
            WHERE AssigneeId = :UserInfo.getUserId() WITH SYSTEM_MODE]) assigned.add(row.PermissionSetId);
        List<PermissionSetAssignment> missing = new List<PermissionSetAssignment>();
        for (PermissionSet ps : [SELECT Id FROM PermissionSet WHERE NamespacePrefix = null
            AND Name IN ('Echo_Bypass_Automation','Echo_Bypass_Validation') WITH SYSTEM_MODE]) {
            if (!assigned.contains(ps.Id)) missing.add(new PermissionSetAssignment(
                AssigneeId=UserInfo.getUserId(), PermissionSetId=ps.Id));
        }
        if (!missing.isEmpty()) insert as system missing;
    }

    private static EchoAction__mdt item(String api, String kind, String stage) {
        return new EchoAction__mdt(DeveloperName='Example', ObjectName__c=api, Operation__c='INSERT',
            ActionType__c=kind, Stage__c=stage, Active__c=true, ExecutionOrder__c=1);
    }

    @IsTest static void nestedScopes() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            EchoAction__mdt welcome = item('Account','FLOW','AFTER');
            EchoAction__mdt note = item('Task','APEX','BEFORE');
            EchoAutomation outerScope = EchoAutomation.disable(Account.SObjectType,
                EchoAutomation.ActionType.FLOW, EchoAutomation.Stage.AFTER);
            try {
                Assert.isTrue(EchoAutomation.isDisabled(welcome));
                Assert.isFalse(EchoAutomation.isDisabled(item('Task','FLOW','AFTER')));
                Assert.isFalse(EchoAutomation.isDisabled(item('Account','APEX','AFTER')));
                Assert.isFalse(EchoAutomation.isDisabled(item('Account','FLOW','BEFORE')));
                EchoAutomation nested = EchoAutomation.disable(EchoAutomation.Stage.BEFORE);
                try {
                    Assert.isTrue(EchoAutomation.isDisabled(note));
                    Assert.isTrue(EchoAutomation.isDisabled(welcome));
                    try {
                        outerScope.close();
                        Assert.fail('Closed out of order');
                    } catch (EchoAutomation.BypassException expected) {
                        Assert.isTrue(EchoAutomation.isDisabled(welcome));
                    }
                } finally { nested.close(); }
                Assert.isFalse(EchoAutomation.isDisabled(note));
                Assert.isTrue(EchoAutomation.isDisabled(welcome));
            } finally { outerScope.close(); }
            Assert.isFalse(EchoAutomation.isDisabled(welcome));
            try {
                outerScope.close();
                Assert.fail('Closed twice');
            } catch (EchoAutomation.BypassException expected) {
                Assert.isFalse(EchoAutomation.isDisabled(welcome));
            }
        }
    }

    @IsTest static void filters() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            EchoAction__mdt note = item('Task','APEX','BEFORE');
            EchoAutomation handle = EchoAutomation.disable(EchoAutomation.ActionType.APEX);
            Assert.isTrue(EchoAutomation.isDisabled(note));
            handle.close();
            handle = EchoAutomation.disable(EchoAutomation.ActionType.APEX, EchoAutomation.Stage.BEFORE);
            Assert.isTrue(EchoAutomation.isDisabled(note));
            handle.close();
            handle = EchoAutomation.disable(Task.SObjectType, EchoAutomation.ActionType.APEX);
            Assert.isTrue(EchoAutomation.isDisabled(note));
            handle.close();
            handle = EchoAutomation.disable(Task.SObjectType, EchoAutomation.Stage.BEFORE);
            Assert.isTrue(EchoAutomation.isDisabled(note));
            handle.close();
            try {
                EchoAutomation.disable(EchoAutomation.ActionType.APEX, EchoAutomation.Stage.VALIDATION);
                Assert.fail('Invalid pair accepted');
            } catch (EchoAutomation.BypassException expected) {
                Assert.isFalse(EchoAutomation.isDisabled(note));
            }
            try {
                EchoAutomation.disableAction('Echo_Missing_39_Example_Registration');
                Assert.fail('Unknown registration accepted');
            } catch (EchoAutomation.BypassException expected) {
                Assert.isFalse(EchoAutomation.isDisabled(note));
            }
        }
    }

    @IsTest static void failedWriteRestoresScope() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            Echo db = Echo.start();
            try {
                EchoAction__mdt rule = item('Account','VALIDATION','VALIDATION');
                rule.Formula__c = 'Name = "X"';
                rule.ErrorMessage__c = 'Rejected X';
                EchoEngine.routes = new Map<String,List<EchoAction__mdt>>{
                    'Account:INSERT:VALIDATION'=>new List<EchoAction__mdt>{rule}
                };
                try {
                    EchoAutomation handle = EchoAutomation.disable(Account.SObjectType, EchoAutomation.Stage.AFTER);
                    try {
                        db.insertRecords(new List<Account>{new Account(Name='X')});
                        Assert.fail('After-save scope must not suppress validation');
                    } finally { handle.close(); }
                } catch (Echo.RejectedException expected) {
                    Assert.isFalse(EchoAutomation.isDisabled(item('Account','FLOW','AFTER')));
                    Assert.areEqual(0, db.count(Account.SObjectType));
                }
            } finally { db.stop(); }
        }
    }

    @IsTest static void validationTraceAndRestore() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            Echo db = Echo.start();
            try {
                db.enableTracing();
                EchoAction__mdt rule = item('Account','VALIDATION','VALIDATION');
                rule.Formula__c = 'Name = "X"';
                rule.ErrorMessage__c = 'Rejected X';
                EchoEngine.routes = new Map<String,List<EchoAction__mdt>>{
                    'Account:INSERT:VALIDATION'=>new List<EchoAction__mdt>{rule}
                };
                EchoAutomation handle = EchoAutomation.disable(Account.SObjectType, EchoAutomation.Stage.VALIDATION);
                try {
                    db.insertRecords(new List<Account>{new Account(Name='X')});
                    db.expectAction('Example').neverExecuted();
                    Assert.areEqual('BYPASSED', db.history.events[0].outcome);
                    Assert.areEqual('Example', db.history.events[0].action);
                } finally { handle.close(); }
                try {
                    db.insertRecords(new List<Account>{new Account(Name='X')});
                    Assert.fail('Validation should be restored');
                } catch (Echo.RejectedException expected) {
                    Assert.areEqual(1, db.count(Account.SObjectType));
                }
            } finally { db.stop(); }
        }
    }
}
