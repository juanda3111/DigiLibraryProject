@IsTest
private class OpenLibraryServiceTest {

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

    @IsTest
    static void searchBooksReturnsExternalBooks() {
        // Mock a successful Open Library API response.
        String mockBody =
            '{"docs":[' +
            '{"title":"The Hobbit","author_name":["J. R. R. Tolkien"]},' +
            '{"title":"Clean Code","author_name":["Robert C. Martin"]},' +
            '{"title":"The Hobbit","author_name":["Duplicate Author"]}' +
            ']}';

        Test.setMock(
            HttpCalloutMock.class,
            new OpenLibrarySearchMock(200, mockBody)
        );

        Test.startTest();

        // Call the external API service.
        List<OpenLibraryService.ExternalBook> results =
            OpenLibraryService.searchBooks('hobbit');

        Test.stopTest();

        // Validate parsed external results.
        System.assertEquals(2, results.size(), 'Duplicate titles should be removed.');
        System.assertEquals('The Hobbit', results[0].title, 'The first book title should match.');
        System.assertEquals('J. R. R. Tolkien', results[0].author, 'The first author should match.');
    }

    @IsTest
    static void searchBooksReturnsEmptyListWhenSearchTermIsBlank() {
        Test.startTest();

        // Blank search should not call the external API.
        List<OpenLibraryService.ExternalBook> results =
            OpenLibraryService.searchBooks('');

        Test.stopTest();

        // Validate empty result.
        System.assertEquals(0, results.size(), 'Blank search should return no external results.');
    }

    @IsTest
    static void searchBooksReturnsEmptyListWhenApiFails() {
        // Mock an API failure response.
        Test.setMock(
            HttpCalloutMock.class,
            new OpenLibrarySearchMock(500, '{"error":"Server error"}')
        );

        Test.startTest();

        // API failure should be handled safely.
        List<OpenLibraryService.ExternalBook> results =
            OpenLibraryService.searchBooks('failure');

        Test.stopTest();

        // Validate graceful failure.
        System.assertEquals(0, results.size(), 'API failure should return no external results.');
    }

    @IsTest
    static void searchBooksReturnsEmptyListWhenJsonIsInvalid() {
        // Mock invalid JSON response.
        Test.setMock(
            HttpCalloutMock.class,
            new OpenLibrarySearchMock(200, 'invalid-json')
        );

        Test.startTest();

        // Invalid JSON should be caught safely.
        List<OpenLibraryService.ExternalBook> results =
            OpenLibraryService.searchBooks('invalid');

        Test.stopTest();

        // Validate graceful failure.
        System.assertEquals(0, results.size(), 'Invalid JSON should return no external results.');
    }

    @IsTest
    static void normalizeTitleReturnsExpectedValue() {
        Test.startTest();

        // Normalize title for matching.
        String normalizedTitle = OpenLibraryService.normalizeTitle('  Clean Code  ');

        Test.stopTest();

        // Validate normalized value.
        System.assertEquals('clean code', normalizedTitle, 'Title should be trimmed and lowercase.');
    }
}