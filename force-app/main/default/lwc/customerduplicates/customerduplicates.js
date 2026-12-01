import forRecordDuplicates from '@salesforce/apex/AccountDuplicateController.forRecord';
import cleanupList from '@salesforce/apex/AccountDuplicateController.cleanupList';
import maxEditDistance from '@salesforce/apex/AccountDuplicateController.maxEditDistance';
import { LightningElement } from 'lwc';

/**
 * [SCRUM-497] Wahrscheinliche-Dublettes of a customer.
 * Surfaces: the hand-cleanup list AppPage (AC8, ADR-10) and, as a record component, the
 * customer record (AC6). It renders CustomerDuplicateService only (ADR-6) and writes nothing
 * (ADR-2). Every row carries a link the colleague can open (AC8/PO), and the cleanup list
 * prints the bounds that produced it (R6), because a row count is never a pair count.
 */
export default class CustomerDuplicates extends LightningElement {
    recordId = null;
    rows = [];
    headline = '';
    loading = false;
    editDistance = null;
    bounds = '';

    async connectedCallback() {
        try {
            this.editDistance = await maxEditDistance();
            this.loading = true;
            if (this.recordId) {
                this.rows = await forRecordDuplicates({ recordId: this.recordId });
                this.headline = 'Wahrscheinliche Dublettes of this customer';
            } else {
                const list = await cleanupList();
                this.rows = list.rows || [];
                this.headline = 'Customers that probably belong together';
                this.bounds = this.boundsLine(list);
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

    // R6: the caps are printed, so the colleague knows the list may be cut and undercounted.
    boundsLine(list) {
        if (!list) {
            return '';
        }
        const parts = [
            `${list.rows?.length ?? 0} rows are listed`,
            `the engine stops at ${list.limit ?? '?'} rows`,
            `${list.maxBucket ?? '?'} customers per name/city/website bucket are compared, ` +
            `so big families are undercounted`,
        ];
        if (list.scanned !== undefined) {
            parts.unshift(`${list.scanned} customers were scanned`);
        }
        if ((list.fixtureRows ?? 0) > 0) {
            parts.push(
                `${list.fixtureRows} pairs belong to the fixture families ` +
                `'${list.fixtureFamilies ?? ''}' of other tickets — counted, not listed`
            );
        }
        if (list.truncated) {
            parts.push('the list is TRUNCATED, more pairs exist than are shown');
        }
        return parts.join(' — ');
    }

    errorMessage(e) {
        return e?.message || 'The duplicate check is not available for this reader.';
    }
}
