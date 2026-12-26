@IsTest
private class EchoNativeTest {
    @TestSetup static void grantAccess() {
        List<PermissionSet> sets = [SELECT Id FROM PermissionSet WHERE Name IN
            ('Echo_Flow_Actions','Echo_Intake_User','Echo_Registry_Admin','Echo_Bypass_Automation')];
        Set<Id> existing = new Set<Id>();
        for (PermissionSetAssignment grantRow : [SELECT PermissionSetId FROM PermissionSetAssignment
                WHERE AssigneeId = :UserInfo.getUserId()]) existing.add(grantRow.PermissionSetId);
        List<PermissionSetAssignment> missing = new List<PermissionSetAssignment>();
        for (PermissionSet ps : sets) if (!existing.contains(ps.Id)) {
            missing.add(new PermissionSetAssignment(AssigneeId=UserInfo.getUserId(),PermissionSetId=ps.Id));
        }
        if (!missing.isEmpty()) insert missing;
    }

    @IsTest static void bypassWelcomeOnly() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            EchoAutomation handle = EchoAutomation.disableAction('Welcome_Task');
            Account first = new Account(Name='Scoped',AccountNumber='ac- 42',Managed_Intake__c=true);
            try {
                insert first;
            } finally { handle.close(); }
            List<Task> tasks = CustomerService.tasksFor(new Set<Id>{first.Id});
            Assert.areEqual(1, tasks.size());
            Assert.areEqual('[Intake] Review AC-42',tasks[0].Subject);
            Assert.areEqual('Account onboarding',tasks[0].Description);
            Account second = new Account(Name='Restored',AccountNumber='ac- 43',Managed_Intake__c=true);
            insert second;
            Assert.areEqual(2, CustomerService.tasksFor(new Set<Id>{second.Id}).size());
        }
    }

    @IsTest static void nativeAndMemoryDispatchOnce() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            Account draft = new Account(Name='Acme',AccountNumber='ac- 42',Managed_Intake__c=true);
            Echo db = Echo.start();
            List<String> expectedTrace;
            String expectedAccountNumber;
            Set<String> subjects = new Set<String>();
            try {
                CustomerService.onboard(new List<Account>{draft});
                expectedAccountNumber = (String)db.findById(draft.Id).get('AccountNumber');
                for (Task t : CustomerService.tasksFor(new Set<Id>{draft.Id})) subjects.add(t.Subject);
                expectedTrace = db.trace();
            } finally { db.stop(); }
            EchoEngine.trace.clear();
            Account actual = new Account(Name='Acme',AccountNumber='ac- 42',Managed_Intake__c=true);
            CustomerService.onboard(new List<Account>{actual});
            Assert.areEqual(expectedTrace,EchoEngine.trace);
            Assert.areEqual(7,EchoEngine.trace.size());
            Account persisted = [SELECT AccountNumber FROM Account WHERE Id=:actual.Id];
            Assert.areEqual(expectedAccountNumber,persisted.AccountNumber);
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
        Assert.areEqual(3,EchoEngine.trace.size());
    }

    @IsTest static void plainAccountIsUnaffected() {
        Account a = new Account(Name='Regular');
        insert a;
        Assert.isTrue(EchoEngine.trace.isEmpty());
        Assert.areEqual(0,[SELECT COUNT() FROM Task WHERE WhatId=:a.Id]);
    }

    @IsTest static void validateAdminDrafts() {
        System.runAs(new User(Id=UserInfo.getUserId())) {
            List<EchoAction__mdt> actions = EchoAdmin.listActions();
            Assert.isTrue(actions.size() >= 6);
            for (EchoAction__mdt a : actions) {
                Assert.isTrue(EchoAdmin.validateDraft(JSON.serialize(a)).contains('passed'));
            }
            try {
                EchoAdmin.validateDraft('{"ObjectName__c":"Account"}');
                Assert.fail('Invalid draft was accepted');
            } catch (AuraHandledException expected) {
                Assert.isNotNull(expected);
            }
        }
    }
  @IsTest static void nativeProfileAndBudget(){
    EchoTrace report=EchoTrace.start(EchoTrace.Level.DETAILED);
    try{
      EchoBudget limitsBudget=new EchoBudget(report);
      limitsBudget.maxDml(1).maxDepth(1);
      Account draft=new Account(Name='Native example',Managed_Intake__c=true,AccountNumber='invalid');
      Database.SaveResult result=Database.insert(draft,false);
      Assert.isFalse(result.isSuccess());
      Assert.areEqual('REJECTED',report.events[report.events.size()-1].outcome);
      limitsBudget.verify();
    } finally {report.stop();}
    Assert.isNull(EchoTrace.current);
  }
    private static EchoAction__mdt rule(String key,String expr,String gate) {
        return new EchoAction__mdt(DeveloperName=key,MasterLabel=key,ObjectName__c='Account',
            Operation__c='UPDATE',Stage__c='VALIDATION',ActionType__c='VALIDATION',
            ExecutionOrder__c=10,Active__c=true,IncludePrior__c=false,Formula__c=expr,
            EntryCondition__c=gate,ErrorMessage__c=key);
    }
    private static void registerRules(){
        EchoEngine.routes=new Map<String,List<EchoAction__mdt>>{
            'Account:UPDATE:VALIDATION'=>new List<EchoAction__mdt>{
                rule('CheckName','Parent.Name = "Blocked"',null),
                rule('CheckCity','Parent.BillingCity = "Bonn"',null),
                rule('Gated','Parent.Phone = "123"','Name = "Never"')
            }};
    }
    @IsTest static void nativeParentsReadOnce(){
        Account parent=new Account(Name='Head office',BillingCity='Berlin');
        insert parent;
        List<Account> children=new List<Account>();
        for(Integer i=0;i<200;i++) children.add(new Account(Name='Child '+i,ParentId=parent.Id));
        insert children;
        registerRules();
        Integer startQueries=Limits.getQueries();
        update children;
        Assert.areEqual(1,Limits.getQueries()-startQueries,'Two unconditional rules share one read');
    }
    @IsTest static void uncachedParentBaseline(){
        Account parent=new Account(Name='Parent',BillingCity='Berlin');
        insert parent;
        Account child=new Account(Name='Child',ParentId=parent.Id);
        insert child;
        registerRules();
        EchoCache.setEnabled(false);
        try {
            Integer startQueries=Limits.getQueries();
            update child;
            Assert.areEqual(2,Limits.getQueries()-startQueries);
        } finally { EchoCache.setEnabled(true); }
    }
}
