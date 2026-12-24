// Deliberately omit the sharing declaration. The test runner calls this from without sharing.
@IsTest
public class EchoParityDefault {
    public static void verify(Id otherId,Set<Id> ids) {
        EchoParityChecks.verify(otherId,ids,false);
    }
}
