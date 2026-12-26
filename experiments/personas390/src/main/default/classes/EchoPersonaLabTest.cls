@IsTest
private class EchoPersonaLabTest {
    @IsTest static void overlappingNativeGrants() {
        Integer beforeQueries = Limits.getQueries();
        EchoPersona advisor = EchoPersona.fromPermissionSets('Advisor',
            new Set<String>{'Echo_Persona_Base','Echo_Persona_Premium'});
        Assert.isTrue(Limits.getQueries()-beforeQueries <= 5);
        Assert.isTrue(advisor.allows('UPDATE','Account','Phone'));
        Assert.isTrue(advisor.allows('READ','Account','Description'));

        EchoPersona assistant = advisor.copy('Assistant').revokePermissionSet('Echo_Persona_Premium');
        Assert.areEqual('Assistant',assistant.label);
        Assert.isTrue(assistant.allows('READ','Account','Phone'));
        Assert.isFalse(assistant.allows('READ','Account','Description'));
        Assert.isFalse(assistant.allows('UPDATE','Account',null));
        Assert.isTrue(assistant.hasPermission('Echo_System_With_Sharing'));
        Assert.isFalse(assistant.hasPermission('Echo_System_Without_Sharing'));

        EchoPersona premium = advisor.copy('Premium only').revokePermissionSet('Echo_Persona_Base');
        Assert.isTrue(premium.hasPermission('Echo_System_With_Sharing'));
        Assert.isTrue(premium.allows('READ','Account','Phone'));
        Assert.isTrue(premium.allows('UPDATE','Account','Phone'));
        EchoPersona limited = advisor.copy('Limited').denyFields('Account','Phone')
            .revokePermission('Echo_System_With_Sharing').revokePermissionSet('Echo_Persona_Base');
        Assert.isFalse(limited.hasPermission('Echo_System_With_Sharing'));
        Assert.isFalse(limited.allows('READ','Account','Phone'));
        limited.allowReadFields('Account','Phone');
        Assert.isTrue(limited.allows('READ','Account','Phone'));
        Assert.isFalse(limited.allows('UPDATE','Account','Phone'));

        Echo db = Echo.start();
        try {
            Account a = new Account(Name='Demo',Phone='123',Description='Internal');
            db.insertRecords(new List<Account>{a});
            db.asPersona(advisor);
            IEchoSelector q = EchoSelector.of('Account').over('Id,Description')
                .filter('Id = :key').bindParams(new Map<String,Object>{'key'=>a.Id});
            Assert.areEqual('Internal',((List<Account>)q.executeQuery())[0].Description);
            db.asPersona(assistant);
            assistant.revokePermissionSet('Echo_Persona_Base');
            Assert.isTrue(EchoStore.hasPermission('Echo_System_With_Sharing'));
            try {
                q.executeQuery();
                Assert.fail('Premium data survived the switch');
            } catch (EchoPersona.AccessDeniedException ex) {
                Assert.isTrue(ex.getMessage().contains('Account.Description'));
            }
            db.asPersona(assistant);
            Assert.isFalse(EchoStore.hasPermission('Echo_System_With_Sharing'));
            Assert.isFalse(assistant.allows('READ','Account',null));
            Assert.isTrue(advisor.hasPermission('Echo_System_Without_Sharing'));
            db.assertNoDatabaseAccess();
        } finally { db.stop(); }
    }
}
