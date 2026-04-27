public with sharing class LoanManagementTriggerHandler {

    public static void handleBeforeInsert(List<Library_Book_Loan__c> newLoans) {
        // Count requested loans per book.
        Map<Id, Integer> bookLoanCountMap = new Map<Id, Integer>();

        for (Library_Book_Loan__c loan : newLoans) {
            if (loan.Book__c != null) {
                Integer currentCount = bookLoanCountMap.containsKey(loan.Book__c)
                    ? bookLoanCountMap.get(loan.Book__c)
                    : 0;

                bookLoanCountMap.put(loan.Book__c, currentCount + 1);
            }
        }

        // Stop if no books were selected.
        if (bookLoanCountMap.isEmpty()) {
            return;
        }

        // Lock books to avoid inventory conflicts.
        Map<Id, Library_Book__c> booksMap = new Map<Id, Library_Book__c>(
            [
                SELECT Id, Available_Copies__c
                FROM Library_Book__c
                WHERE Id IN :bookLoanCountMap.keySet()
                FOR UPDATE
            ]
        );

        List<Library_Book__c> booksToUpdate = new List<Library_Book__c>();

        for (Id bookId : bookLoanCountMap.keySet()) {
            Library_Book__c book = booksMap.get(bookId);
            Integer requestedLoans = bookLoanCountMap.get(bookId);

            // Validate available copies.
            if (
                book == null ||
                book.Available_Copies__c == null ||
                book.Available_Copies__c < requestedLoans
            ) {
                for (Library_Book_Loan__c loan : newLoans) {
                    if (loan.Book__c == bookId) {
                        loan.addError('No available copies for this book.');
                    }
                }
            } else {
                // Decrease available copies.
                book.Available_Copies__c = book.Available_Copies__c - requestedLoans;
                booksToUpdate.add(book);
            }
        }

        // Save inventory changes.
        if (!booksToUpdate.isEmpty()) {
            update booksToUpdate;
        }
    }

    public static void handleAfterDelete(List<Library_Book_Loan__c> deletedLoans) {
        // Count returned loans per book.
        Map<Id, Integer> bookReturnCountMap = new Map<Id, Integer>();

        for (Library_Book_Loan__c loan : deletedLoans) {
            if (loan.Book__c != null) {
                Integer currentCount = bookReturnCountMap.containsKey(loan.Book__c)
                    ? bookReturnCountMap.get(loan.Book__c)
                    : 0;

                bookReturnCountMap.put(loan.Book__c, currentCount + 1);
            }
        }

        // Stop if no books were found.
        if (bookReturnCountMap.isEmpty()) {
            return;
        }

        // Get related books.
        Map<Id, Library_Book__c> booksMap = new Map<Id, Library_Book__c>(
            [
                SELECT Id, Available_Copies__c, Total_Copies__c
                FROM Library_Book__c
                WHERE Id IN :bookReturnCountMap.keySet()
            ]
        );

        List<Library_Book__c> booksToUpdate = new List<Library_Book__c>();

        for (Id bookId : bookReturnCountMap.keySet()) {
            Library_Book__c book = booksMap.get(bookId);

            if (book != null) {
                Integer returnedCopies = bookReturnCountMap.get(bookId);

                Decimal currentAvailableCopies = book.Available_Copies__c == null
                    ? 0
                    : book.Available_Copies__c;

                Decimal totalCopies = book.Total_Copies__c == null
                    ? 0
                    : book.Total_Copies__c;

                // Increase copies without exceeding total.
                book.Available_Copies__c = Math.min(
                    currentAvailableCopies + returnedCopies,
                    totalCopies
                );

                booksToUpdate.add(book);
            }
        }

        // Save inventory changes.
        if (!booksToUpdate.isEmpty()) {
            update booksToUpdate;
        }
    }
}