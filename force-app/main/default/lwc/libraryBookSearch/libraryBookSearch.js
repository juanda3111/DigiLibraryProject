import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

import searchBooks from '@salesforce/apex/LibraryService.searchBooks';
import loanBook from '@salesforce/apex/LibraryService.loanBook';

export default class LibraryBookSearch extends LightningElement {
    searchTerm = '';
    books = [];
    selectedBook;
    selectedBorrowerId;

    isLoading = false;
    isModalOpen = false;
    hasSearched = false;

    // Check if books are available.
    get hasBooks() {
        return this.books && this.books.length > 0;
    }

    // Show message when no books are found.
    get showNoResults() {
        return this.hasSearched && !this.isLoading && !this.hasBooks;
    }

    // Disable loan button until required data is selected.
    get isLoanButtonDisabled() {
        return !this.selectedBook || !this.selectedBorrowerId || this.isLoading;
    }

    // Store search input value.
    handleSearchTermChange(event) {
        this.searchTerm = event.target.value;
    }

    // Run search when pressing Enter.
    handleSearchKeyUp(event) {
        if (event.key === 'Enter') {
            this.handleSearch();
        }
    }

    // Call Apex to search books.
    async handleSearch() {
        this.isLoading = true;
        this.hasSearched = true;

        try {
            this.books = await searchBooks({
                searchTerm: this.searchTerm
            });
        } catch (error) {
            this.books = [];
            this.showToast('Error', this.getErrorMessage(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // Open modal with selected book details.
    handleViewDetails(event) {
        const bookId = event.currentTarget.dataset.id;

        this.selectedBook = this.books.find((book) => book.Id === bookId);
        this.selectedBorrowerId = null;
        this.isModalOpen = true;
    }

    // Store selected borrower Contact Id.
    handleBorrowerChange(event) {
        this.selectedBorrowerId = event.detail.recordId;
    }

    // Close modal and clear selected data.
    handleCloseModal() {
        this.isModalOpen = false;
        this.selectedBook = null;
        this.selectedBorrowerId = null;
    }

    // Call Apex to create a book loan.
    async handleLoanRequest() {
        if (!this.selectedBook || !this.selectedBorrowerId) {
            this.showToast('Missing Information', 'Please select a borrower.', 'warning');
            return;
        }

        this.isLoading = true;

        try {
            await loanBook({
                bookId: this.selectedBook.Id,
                borrowerId: this.selectedBorrowerId
            });

            this.showToast('Success', 'Loan request submitted successfully.', 'success');

            this.handleCloseModal();

            // Refresh results after loan creation.
            await this.handleSearch();
        } catch (error) {
            this.showToast('Error', this.getErrorMessage(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // Display toast notification.
    showToast(title, message, variant) {
        this.dispatchEvent(
            new ShowToastEvent({
                title,
                message,
                variant
            })
        );
    }

    // Extract readable error message.
    getErrorMessage(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }

        if (error && error.message) {
            return error.message;
        }

        return 'Unexpected error occurred.';
    }
}