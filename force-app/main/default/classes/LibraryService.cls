public with sharing class LibraryService {

    // Default loan duration in days.
    private static final Integer DEFAULT_LOAN_DAYS = 14;

    // Default inventory when importing an external book.
    private static final Integer DEFAULT_IMPORTED_COPIES = 1;

    public class BookSearchResult {
        @AuraEnabled public String resultKey { get; set; }
        @AuraEnabled public Id bookId { get; set; }
        @AuraEnabled public String title { get; set; }
        @AuraEnabled public String author { get; set; }
        @AuraEnabled public Decimal availableCopies { get; set; }
        @AuraEnabled public Decimal totalCopies { get; set; }
        @AuraEnabled public Boolean isRegistered { get; set; }
        @AuraEnabled public Boolean canRequestLoan { get; set; }
        @AuraEnabled public Boolean canImport { get; set; }
        @AuraEnabled public String source { get; set; }
    }

    @AuraEnabled
    public static List<BookSearchResult> searchBooks(String searchTerm) {
        // Return local books only when the search term is empty.
        if (String.isBlank(searchTerm)) {
            return getDefaultLocalBooks();
        }

        Map<String, BookSearchResult> resultsByTitle = new Map<String, BookSearchResult>();

        // Search registered Salesforce books using SOSL.
        List<Library_Book__c> localBooks = searchLocalBooks(searchTerm);

        for (Library_Book__c book : localBooks) {
            BookSearchResult result = buildRegisteredResult(book);
            resultsByTitle.put(OpenLibraryService.normalizeTitle(book.Title__c), result);
        }

        // Search external books using Open Library API.
        List<OpenLibraryService.ExternalBook> externalBooks =
            OpenLibraryService.searchBooks(searchTerm);

        // Find which external books already exist locally.
        Map<String, Library_Book__c> registeredExternalBooks =
            findRegisteredBooksByExternalTitles(externalBooks);

        for (OpenLibraryService.ExternalBook externalBook : externalBooks) {
            String normalizedTitle = OpenLibraryService.normalizeTitle(externalBook.title);

            if (String.isBlank(normalizedTitle)) {
                continue;
            }

            // Avoid duplicate display when local SOSL already returned the book.
            if (resultsByTitle.containsKey(normalizedTitle)) {
                continue;
            }

            Library_Book__c registeredBook = registeredExternalBooks.get(normalizedTitle);

            if (registeredBook != null) {
                resultsByTitle.put(normalizedTitle, buildRegisteredResult(registeredBook));
            } else {
                resultsByTitle.put(normalizedTitle, buildExternalResult(externalBook));
            }
        }

        return new List<BookSearchResult>(resultsByTitle.values());
    }

    @AuraEnabled
    public static Id importBook(String title, String author) {
        // Validate required title.
        if (String.isBlank(title)) {
            throw new AuraHandledException('Book title is required.');
        }

        String cleanTitle = title.trim();
        String cleanAuthor = String.isBlank(author) ? 'Unknown Author' : author.trim();

        // Avoid duplicate imports by title.
        List<Library_Book__c> existingBooks = [
            SELECT Id
            FROM Library_Book__c
            WHERE Title__c = :cleanTitle
            LIMIT 1
        ];

        if (!existingBooks.isEmpty()) {
            return existingBooks[0].Id;
        }

        // Create a local Salesforce book from external metadata.
        Library_Book__c book = new Library_Book__c();

        if (Library_Book__c.Name.getDescribe().isCreateable()) {
            book.put('Name', cleanTitle);
        }

        book.Title__c = cleanTitle;
        book.Author__c = cleanAuthor;
        book.Available_Copies__c = DEFAULT_IMPORTED_COPIES;
        book.Total_Copies__c = DEFAULT_IMPORTED_COPIES;

        insert book;

        return book.Id;
    }

    @AuraEnabled
    public static void loanBook(Id bookId, Id borrowerId) {
        // Validate required book input.
        if (bookId == null) {
            throw new AuraHandledException('Book Id is required.');
        }

        // Validate required borrower input.
        if (borrowerId == null) {
            throw new AuraHandledException('Borrower Id is required.');
        }

        // Lock the book before checking inventory.
        List<Library_Book__c> books = [
            SELECT Id, Available_Copies__c
            FROM Library_Book__c
            WHERE Id = :bookId
            LIMIT 1
            FOR UPDATE
        ];

        // Validate that the book exists.
        if (books.isEmpty()) {
            throw new AuraHandledException('Book was not found.');
        }

        Library_Book__c book = books[0];

        // Validate available copies.
        if (book.Available_Copies__c == null || book.Available_Copies__c <= 0) {
            throw new NoAvailableCopiesException('No available copies for this book.');
        }

        // Create the loan record.
        Library_Book_Loan__c loan = new Library_Book_Loan__c();
        loan.Book__c = bookId;
        loan.Borrower__c = borrowerId;
        loan.Loan_Start_Date__c = Date.today();
        loan.Loan_End_Date__c = Date.today().addDays(DEFAULT_LOAN_DAYS);

        // Let the trigger update inventory.
        insert loan;
    }

    private static List<BookSearchResult> getDefaultLocalBooks() {
        // Return local books when no search term is provided.
        List<BookSearchResult> results = new List<BookSearchResult>();

        for (Library_Book__c book : [
            SELECT Id, Title__c, Author__c, Available_Copies__c, Total_Copies__c
            FROM Library_Book__c
            ORDER BY Title__c
            LIMIT 50
        ]) {
            results.add(buildRegisteredResult(book));
        }

        return results;
    }

    private static List<Library_Book__c> searchLocalBooks(String searchTerm) {
        // Prepare the SOSL search term.
        String searchKey = '*' + String.escapeSingleQuotes(searchTerm.trim()) + '*';

        // Search books locally by title or author.
        List<List<SObject>> searchResults = [
            FIND :searchKey
            IN ALL FIELDS
            RETURNING Library_Book__c (
                Id,
                Title__c,
                Author__c,
                Available_Copies__c,
                Total_Copies__c
                ORDER BY Title__c
                LIMIT 50
            )
        ];

        List<Library_Book__c> books = new List<Library_Book__c>();

        if (!searchResults.isEmpty()) {
            for (SObject result : searchResults[0]) {
                books.add((Library_Book__c) result);
            }
        }

        return books;
    }

    private static Map<String, Library_Book__c> findRegisteredBooksByExternalTitles(
        List<OpenLibraryService.ExternalBook> externalBooks
    ) {
        // Collect external titles to match them against Salesforce books.
        Set<String> externalTitles = new Set<String>();

        for (OpenLibraryService.ExternalBook externalBook : externalBooks) {
            if (!String.isBlank(externalBook.title)) {
                externalTitles.add(externalBook.title.trim());
            }
        }

        Map<String, Library_Book__c> booksByTitle = new Map<String, Library_Book__c>();

        if (externalTitles.isEmpty()) {
            return booksByTitle;
        }

        // Match API books with existing local books by title.
        for (Library_Book__c book : [
            SELECT Id, Title__c, Author__c, Available_Copies__c, Total_Copies__c
            FROM Library_Book__c
            WHERE Title__c IN :externalTitles
            LIMIT 50
        ]) {
            booksByTitle.put(OpenLibraryService.normalizeTitle(book.Title__c), book);
        }

        return booksByTitle;
    }

    private static BookSearchResult buildRegisteredResult(Library_Book__c book) {
        // Build a result for a Salesforce book.
        BookSearchResult result = new BookSearchResult();

        result.resultKey = 'local-' + String.valueOf(book.Id);
        result.bookId = book.Id;
        result.title = book.Title__c;
        result.author = book.Author__c;
        result.availableCopies = book.Available_Copies__c;
        result.totalCopies = book.Total_Copies__c;
        result.isRegistered = true;
        result.canRequestLoan = book.Available_Copies__c != null && book.Available_Copies__c > 0;
        result.canImport = false;
        result.source = 'Salesforce';

        return result;
    }

    private static BookSearchResult buildExternalResult(OpenLibraryService.ExternalBook externalBook) {
        // Build a result for an Open Library book.
        BookSearchResult result = new BookSearchResult();

        result.resultKey = 'external-' + OpenLibraryService.normalizeTitle(externalBook.title);
        result.bookId = null;
        result.title = externalBook.title;
        result.author = externalBook.author;
        result.availableCopies = null;
        result.totalCopies = null;
        result.isRegistered = false;
        result.canRequestLoan = false;
        result.canImport = true;
        result.source = 'Open Library';

        return result;
    }
}