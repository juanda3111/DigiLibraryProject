trigger LoanManagementTrigger on Library_Book_Loan__c (
    before insert,
    after delete
) {
    // Handle new loans.
    if (Trigger.isBefore && Trigger.isInsert) {
        LoanManagementTriggerHandler.handleBeforeInsert(Trigger.new);
    }

    // Handle deleted loans.
    if (Trigger.isAfter && Trigger.isDelete) {
        LoanManagementTriggerHandler.handleAfterDelete(Trigger.old);
    }
}