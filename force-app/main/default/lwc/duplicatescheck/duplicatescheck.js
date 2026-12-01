import precheckDuplicates from '@salesforce/apex/AccountDuplicateController.precheck';
import maxEditDistance from '@salesforce/apex/AccountDuplicateController.maxEditDistance';
import { LightningElement } from 'lwc';

/**
 * [SCRUM-497] AC1 literal reading: before the customer is saved the colleague types
 * name, city and website here and sees the existing customers that look alike.
 * This page never saves a customer and never blocks one (ADR-2).
 */
export default class DuplicateCheckBeforeSave extends LightningElement {
    newName = '';
    newCity = '';
    newWebsite = '';
    rows = [];
    headline = 'Dublettes-Check before saving — nothing is stored here';
    loading = false;
    editDistance = null;

    async connectedCallback() {
        try {
            this.editDistance = await maxEditDistance();
        } catch (e) {
            this.headline = this.errorMessage(e);
        }
    }

    async checkInput() {
        if (!this.newName) {
            return;
        }
        this.rows = [];
        this.loading = true;
        try {
            this.rows = await precheckDuplicates({
                name: this.newName,
                city: this.newCity,
                website: this.newWebsite,
            });
            this.headline = 'Wahrscheinliche Dublettes for the typed customer';
        } catch (e) {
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