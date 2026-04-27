public class NoAvailableCopiesException extends Exception {

    // Returns the business error code for this exception.
    public String getErrorCode() {
        return 'NO_AVAILABLE_COPIES';
    }
}