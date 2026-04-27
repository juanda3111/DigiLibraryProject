public with sharing class OpenLibraryService {

    // Open Library Search API base endpoint.
    private static final String OPEN_LIBRARY_SEARCH_URL = 'https://openlibrary.org/search.json?q=';

    public class ExternalBook {
        public String title;
        public String author;

        public ExternalBook(String title, String author) {
            this.title = title;
            this.author = author;
        }
    }

    // DTO used to deserialize the Open Library response.
    private class OpenLibraryResponse {
        public List<OpenLibraryDoc> docs;
    }

    // DTO used to deserialize each book returned by Open Library.
    private class OpenLibraryDoc {
        public String title;
        public List<String> author_name;
    }

    public static List<ExternalBook> searchBooks(String searchTerm) {
        // Return no external results when search term is blank.
        if (String.isBlank(searchTerm)) {
            return new List<ExternalBook>();
        }

        List<ExternalBook> externalBooks = new List<ExternalBook>();

        try {
            // Build the encoded API endpoint.
            String endpoint = OPEN_LIBRARY_SEARCH_URL
                + EncodingUtil.urlEncode(searchTerm.trim(), 'UTF-8')
                + '&limit=10';

            HttpRequest request = new HttpRequest();
            request.setEndpoint(endpoint);
            request.setMethod('GET');
            request.setTimeout(10000);

            Http http = new Http();
            HttpResponse response = http.send(request);

            // Keep the local search working if the API fails.
            if (response.getStatusCode() != 200) {
                return externalBooks;
            }

            OpenLibraryResponse openLibraryResponse =
                (OpenLibraryResponse) JSON.deserialize(response.getBody(), OpenLibraryResponse.class);

            if (openLibraryResponse == null || openLibraryResponse.docs == null) {
                return externalBooks;
            }

            Set<String> seenTitles = new Set<String>();

            for (OpenLibraryDoc doc : openLibraryResponse.docs) {
                if (doc == null || String.isBlank(doc.title)) {
                    continue;
                }

                String normalizedTitle = normalizeTitle(doc.title);

                // Avoid duplicate external titles.
                if (seenTitles.contains(normalizedTitle)) {
                    continue;
                }

                seenTitles.add(normalizedTitle);

                String author = 'Unknown Author';

                if (doc.author_name != null && !doc.author_name.isEmpty()) {
                    author = String.join(doc.author_name, ', ');
                }

                externalBooks.add(new ExternalBook(doc.title, author));
            }
        } catch (Exception ex) {
            // Return empty external results if the callout fails.
            return externalBooks;
        }

        return externalBooks;
    }

    public static String normalizeTitle(String title) {
        // Normalize titles for matching.
        if (String.isBlank(title)) {
            return '';
        }

        return title.trim().toLowerCase();
    }
}