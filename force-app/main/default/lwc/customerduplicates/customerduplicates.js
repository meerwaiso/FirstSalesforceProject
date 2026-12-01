import forRecordDuplicates from '@salesforce/apex/AccountDuplicateController.forRecord';
import overviewDuplicates from '@salesforce/apex/AccountDuplicateController.overview';
import maxEditDistance from '@salesforce/apex/AccountDuplicateController.maxEditDistance';
import { LightningElement } from 'lwc';

/**
 * [SCRUM-497] Wahrscheinliche-Dublettes of a customer.
 * Surfaces: the customer record page (AC6, AC10) and the hand-cleanup list AppPage
 * (AC8, ADR-10). It renders CustomerDuplicateService only (ADR-6) and writes nothing (ADR-2).
 */
export default class CustomerDuplicates extends LightningElement {
    recordId = null;
    rows = [];
    headline = '';
    loading = false;
    editDistance = null;

    async connectedCallback() {
        try {
            this.editDistance = await maxEditDistance();
            this.loading = true;
            if (this.recordId) {
                this.rows = await forRecordDuplicates({ recordId: this.recordId });
                this.headline = 'Wahrscheinliche Dublettes of this customer';
            } else {
                this.rows = await overviewDuplicates();
                this.headline = 'Customers that probably belong together';
            }
        } catch (e) {
            this.rows = [];
            this.headline = this.errorMessage(e);
        } finally {
            this.loading = false;
        }
    }

    get hasRows() {
        return (this.rows || []).length > 0;
    }

    errorMessage(e) {
        return e?.message || 'The duplicate check is not available for this reader.';
    }
}