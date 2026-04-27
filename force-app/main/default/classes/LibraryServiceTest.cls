@IsTest
private class LibraryServiceTest {

    private class OpenLibrarySearchMock implements HttpCalloutMock {
        private Integer statusCode;
        private String responseBody;

        public OpenLibrarySearchMock(Integer statusCode, String responseBody) {
            this.statusCode = statusCode;
            this.responseBody = responseBody;
        }

        public HttpResponse respond(HttpRequest request) {
            // Build a mocked HTTP response.
            HttpResponse response = new HttpResponse();
            response.setHeader('Content-Type', 'application/json');
            response.setStatusCode(statusCode);
            response.setBody(responseBody);
            return response;
        }
    }

    private static Library_Book__c createBook(
        String title,
        String author,
        Decimal availableCopies,
        Decimal totalCopies
    ) {
        // Create a test book record.
        Library_Book__c book = new Library_Book__c();

        if (Library_Book__c.Name.getDescribe().isCreateable()) {
            book.put('Name', title);
        }

        book.Title__c = title;
        book.Author__c = author;
        book.Available_Copies__c = availableCopies;
        book.Total_Copies__c = totalCopies;

        insert book;
        return book;
    }

    private static Contact createBorrower() {
        // Create a test borrower contact.
        Contact borrower = new Contact(
            FirstName = 'Test',
            LastName = 'Borrower'
        );

        insert borrower;
        return borrower;
    }

    private static Library_Book_Loan__c buildLoan(Id bookId, Id borrowerId) {
        // Build a loan record without inserting it.
        return new Library_Book_Loan__c(
            Book__c = bookId,
            Borrower__c = borrowerId,
            Loan_Start_Date__c = Date.today(),
            Loan_End_Date__c = Date.today().addDays(14)
        );
    }

    private static LibraryService.BookSearchResult findResultByTitle(
        List<LibraryService.BookSearchResult> results,
        String title
    ) {
        // Find a search result by title.
        for (LibraryService.BookSearchResult result : results) {
            if (result.title == title) {
                return result;
            }
        }

        return null;
    }

    @IsTest
    static void searchBooksReturnsUnifiedLocalAndExternalResults() {
        // Create a local Salesforce book.
        Library_Book__c book = createBook(
            'Clean Code',
            'Robert C. Martin',
            3,
            3
        );

        // Mock local SOSL result.
        Test.setFixedSearchResults(new Id[] { book.Id });

        // Mock external API results.
        String mockBody =
            '{"docs":[' +
            '{"title":"Clean Code","author_name":["Robert C. Martin"]},' +
            '{"title":"External Architecture Book","author_name":["External Author"]}' +
            ']}';

        Test.setMock(
            HttpCalloutMock.class,
            new OpenLibrarySearchMock(200, mockBody)
        );

        Test.startTest();

        // Search local Salesforce records and external API records.
        List<LibraryService.BookSearchResult> results =
            LibraryService.searchBooks('Clean');

        Test.stopTest();

        // Validate local registered result.
        LibraryService.BookSearchResult localResult =
            findResultByTitle(results, 'Clean Code');

        System.assertNotEquals(null, localResult, 'Local book should be returned.');
        System.assertEquals(true, localResult.isRegistered, 'Local book should be registered.');
        System.assertEquals(book.Id, localResult.bookId, 'Local book Id should match.');
        System.assertEquals(Decimal.valueOf('3'), localResult.availableCopies, 'Available copies should match.');
        System.assertEquals('Salesforce', localResult.source, 'Local source should be Salesforce.');

        // Validate external importable result.
        LibraryService.BookSearchResult externalResult =
            findResultByTitle(results, 'External Architecture Book');

        System.assertNotEquals(null, externalResult, 'External book should be returned.');
        System.assertEquals(false, externalResult.isRegistered, 'External book should not be registered.');
        System.assertEquals(true, externalResult.canImport, 'External book should be importable.');
        System.assertEquals('Open Library', externalResult.source, 'External source should be Open Library.');
    }

    @IsTest
    static void searchBooksMatchesExternalBookAlreadyRegisteredLocally() {
        // Create local book that will be matched from the external API result.
        Library_Book__c existingBook = createBook(
            'API Matched Book',
            'Existing Author',
            5,
            5
        );

        // Mock no direct SOSL result.
        Test.setFixedSearchResults(new Id[] {});

        // Mock external API result with the same title as the local book.
        String mockBody =
            '{"docs":[' +
            '{"title":"API Matched Book","author_name":["External Author"]}' +
            ']}';

        Test.setMock(
            HttpCalloutMock.class,
            new OpenLibrarySearchMock(200, mockBody)
        );

        Test.startTest();

        // Search should correlate API result with the existing local book.
        List<LibraryService.BookSearchResult> results =
            LibraryService.searchBooks('API Matched');

        Test.stopTest();

        // Validate matched registered result.
        LibraryService.BookSearchResult matchedResult =
            findResultByTitle(results, 'API Matched Book');

        System.assertNotEquals(null, matchedResult, 'Matched book should be returned.');
        System.assertEquals(true, matchedResult.isRegistered, 'Matched API book should be registered locally.');
        System.assertEquals(existingBook.Id, matchedResult.bookId, 'Matched local book Id should be used.');
        System.assertEquals(Decimal.valueOf('5'), matchedResult.availableCopies, 'Local inventory should be shown.');
        System.assertEquals(false, matchedResult.canImport, 'Already registered book should not be importable.');
    }

    @IsTest
    static void searchBooksReturnsLocalBooksWhenSearchTermIsBlank() {
        // Create a local Salesforce book.
        Library_Book__c book = createBook(
            'Apex Design Patterns',
            'Salesforce Architect',
            2,
            2
        );

        Test.startTest();

        // Blank search returns local books only.
        List<LibraryService.BookSearchResult> results =
            LibraryService.searchBooks('');

        Test.stopTest();

        // Validate default local result.
        System.assertEquals(1, results.size(), 'Blank search should return local books.');
        System.assertEquals(book.Id, results[0].bookId, 'The expected local book should be returned.');
        System.assertEquals(true, results[0].isRegistered, 'The book should be registered.');
        System.assertEquals('Salesforce', results[0].source, 'Source should be Salesforce.');
    }

    @IsTest
    static void importBookCreatesLocalBookFromExternalMetadata() {
        Test.startTest();

        // Import external book into Salesforce.
        Id importedBookId = LibraryService.importBook(
            'Imported Open Library Book',
            'Imported Author'
        );

        Test.stopTest();

        // Validate imported book.
        Library_Book__c importedBook = [
            SELECT Id, Title__c, Author__c, Available_Copies__c, Total_Copies__c
            FROM Library_Book__c
            WHERE Id = :importedBookId
        ];

        System.assertEquals('Imported Open Library Book', importedBook.Title__c);
        System.assertEquals('Imported Author', importedBook.Author__c);
        System.assertEquals(Decimal.valueOf('1'), importedBook.Available_Copies__c);
        System.assertEquals(Decimal.valueOf('1'), importedBook.Total_Copies__c);
    }

    @IsTest
    static void importBookReturnsExistingBookWhenTitleAlreadyExists() {
        // Create an existing local book.
        Library_Book__c existingBook = createBook(
            'Existing Imported Book',
            'Existing Author',
            1,
            1
        );

        Test.startTest();

        // Try to import a book with the same title.
        Id returnedBookId = LibraryService.importBook(
            'Existing Imported Book',
            'Different Author'
        );

        Test.stopTest();

        // Validate duplicate was not created.
        System.assertEquals(existingBook.Id, returnedBookId, 'Existing book Id should be returned.');

        Integer bookCount = [
            SELECT COUNT()
            FROM Library_Book__c
            WHERE Title__c = 'Existing Imported Book'
        ];

        System.assertEquals(1, bookCount, 'Duplicate book should not be created.');
    }

    @IsTest
    static void importBookThrowsErrorWhenTitleIsBlank() {
        Boolean exceptionThrown = false;

        Test.startTest();

        try {
            // Import should fail without a title.
            LibraryService.importBook('', 'Unknown Author');
        } catch (AuraHandledException ex) {
            exceptionThrown = true;
        }

        Test.stopTest();

        // Validate error handling.
        System.assertEquals(true, exceptionThrown, 'Blank title should throw an AuraHandledException.');
    }

    @IsTest
    static void loanBookCreatesLoanAndDecreasesAvailableCopies() {
        // Create test data.
        Library_Book__c book = createBook(
            'Domain-Driven Design',
            'Eric Evans',
            2,
            2
        );

        Contact borrower = createBorrower();

        Test.startTest();

        // Create a loan through the service.
        LibraryService.loanBook(book.Id, borrower.Id);

        Test.stopTest();

        // Validate loan creation.
        List<Library_Book_Loan__c> loans = [
            SELECT Id, Book__c, Borrower__c
            FROM Library_Book_Loan__c
            WHERE Book__c = :book.Id
        ];

        System.assertEquals(1, loans.size(), 'One loan should be created.');
        System.assertEquals(borrower.Id, loans[0].Borrower__c, 'Loan should be assigned to the borrower.');

        // Validate inventory decrease.
        Library_Book__c updatedBook = [
            SELECT Id, Available_Copies__c
            FROM Library_Book__c
            WHERE Id = :book.Id
        ];

        System.assertEquals(Decimal.valueOf('1'), updatedBook.Available_Copies__c, 'Available copies should decrease by one.');
    }

    @IsTest
    static void deletingLoanIncreasesAvailableCopies() {
        // Create test data.
        Library_Book__c book = createBook(
            'Refactoring',
            'Martin Fowler',
            1,
            1
        );

        Contact borrower = createBorrower();

        // Insert loan directly to test trigger behavior.
        Library_Book_Loan__c loan = buildLoan(book.Id, borrower.Id);
        insert loan;

        // Validate inventory decrease after insert.
        Library_Book__c bookAfterLoan = [
            SELECT Id, Available_Copies__c
            FROM Library_Book__c
            WHERE Id = :book.Id
        ];

        System.assertEquals(Decimal.valueOf('0'), bookAfterLoan.Available_Copies__c, 'Available copies should decrease after loan insert.');

        Test.startTest();

        // Delete loan to return the copy.
        delete loan;

        Test.stopTest();

        // Validate inventory increase after delete.
        Library_Book__c bookAfterDelete = [
            SELECT Id, Available_Copies__c
            FROM Library_Book__c
            WHERE Id = :book.Id
        ];

        System.assertEquals(Decimal.valueOf('1'), bookAfterDelete.Available_Copies__c, 'Available copies should increase after loan delete.');
    }

    @IsTest
    static void loanBookThrowsExceptionWhenNoCopiesAreAvailable() {
        // Create test data with no available copies.
        Library_Book__c book = createBook(
            'Unavailable Book',
            'Unknown Author',
            0,
            1
        );

        Contact borrower = createBorrower();

        Boolean exceptionThrown = false;

        Test.startTest();

        try {
            // Try to create a loan when no copies are available.
            LibraryService.loanBook(book.Id, borrower.Id);
        } catch (NoAvailableCopiesException ex) {
            exceptionThrown = true;

            System.assert(
                ex.getMessage().contains('No available copies'),
                'Exception message should explain the inventory issue.'
            );
        }

        Test.stopTest();

        // Validate custom exception.
        System.assertEquals(true, exceptionThrown, 'NoAvailableCopiesException should be thrown.');
    }

    @IsTest
    static void directLoanInsertFailsWhenNoCopiesAreAvailable() {
        // Create test data with no available copies.
        Library_Book__c book = createBook(
            'Zero Inventory Book',
            'Test Author',
            0,
            1
        );

        Contact borrower = createBorrower();

        Library_Book_Loan__c loan = buildLoan(book.Id, borrower.Id);

        Test.startTest();

        // Insert safely to validate trigger addError behavior.
        Database.SaveResult result = Database.insert(loan, false);

        Test.stopTest();

        // Validate failed insert.
        System.assertEquals(false, result.isSuccess(), 'Loan insert should fail when no copies are available.');
        System.assert(
            result.getErrors()[0].getMessage().contains('No available copies'),
            'Error message should explain that no copies are available.'
        );
    }

    @IsTest
    static void bulkLoanInsertDecreasesCopiesCorrectly() {
        // Create test data.
        Library_Book__c book = createBook(
            'Bulk Test Book',
            'Bulk Author',
            3,
            3
        );

        Contact borrowerOne = createBorrower();

        Contact borrowerTwo = new Contact(
            FirstName = 'Second',
            LastName = 'Borrower'
        );

        insert borrowerTwo;

        List<Library_Book_Loan__c> loans = new List<Library_Book_Loan__c>{
            buildLoan(book.Id, borrowerOne.Id),
            buildLoan(book.Id, borrowerTwo.Id)
        };

        Test.startTest();

        // Insert multiple loans for the same book.
        insert loans;

        Test.stopTest();

        // Validate inventory after bulk insert.
        Library_Book__c updatedBook = [
            SELECT Id, Available_Copies__c
            FROM Library_Book__c
            WHERE Id = :book.Id
        ];

        System.assertEquals(Decimal.valueOf('1'), updatedBook.Available_Copies__c, 'Available copies should decrease by two.');
    }

    @IsTest
    static void noAvailableCopiesExceptionReturnsErrorCode() {
        // Create the custom exception.
        NoAvailableCopiesException ex = new NoAvailableCopiesException(
            'No available copies for this book.'
        );

        // Validate custom business error code.
        System.assertEquals(
            'NO_AVAILABLE_COPIES',
            ex.getErrorCode(),
            'The exception should return the expected business error code.'
        );

        // Validate exception message.
        System.assertEquals(
            'No available copies for this book.',
            ex.getMessage(),
            'The exception should keep the expected message.'
        );
    }
}