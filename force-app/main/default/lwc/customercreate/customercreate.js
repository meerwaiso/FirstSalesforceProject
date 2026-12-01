import precheckDuplicates from '@salesforce/apex/AccountDuplicateController.precheck';
import { createRecord } from 'lightning/uiRecordApi';
import ACCOUNT_OBJECT from '@salesforce/schema/Account';
import NAME_FIELD from '@salesforce/schema/Account.Name';
import CITY_FIELD from '@salesforce/schema/Account.BillingCity';
import WEBSITE_FIELD from '@salesforce/schema/Account.Website';

/**
 * [SCRUM-497] R2: this is the CREATE ENTRY POINT, not a page where the colleague
 * re-types the customer next to the real form. The check always runs on the typed
 * values BEFORE anything is written: the save handler re-runs it whenever the input
 * moved since the last check, so no record is ever stored unchecked (AC1a).
 * Never blocking (AC1/ADR-2): after the findings are shown the colleague can save.
 * AC5: the saved record carries exactly the typed values.
 */
export default class NewCustomerChecked extends LightningElement {
    newName = '';
    newCity = '';
    newWebsite = '';

    rows = [];
    headline = 'Neue Kunden — Wahrscheinliche Dublettes first';
    checkState = 'Nothing checked yet — type a name, then save.';
    loading = false;

    checkedName = null;
    checkedCity = null;
    checkedWebsite = null;

    savedId = null;
    savedName = null;
    saveError = null;

    async checkInput() {
        await this.runCheck();
    }

    async runCheck() {
        if (!this.newName) {
            return;
        }
        this.loading = true;
        this.rows = [];
        try {
            this.rows = await precheckDuplicates({
                name: this.newName,
                city: this.newCity,
                website: this.newWebsite,
            });
            this.checkState = this.rows.length
                ? 'Probable duplicates found — review them, then save anyway if they are different customers.'
                : 'No probable duplicate found — saving this customer touches nothing else.';
            this.headline = 'Wahrscheinliche Dublettes for the typed customer';
            this.checkedName = this.newName;
            this.checkedCity = this.newCity;
            this.checkedWebsite = this.newWebsite;
        } catch (e) {
            // The warning degrades, it never blocks the save (ADR-2).
            this.rows = [];
            this.checkState = 'The duplicate check is not available for this reader — the save still works.';
            this.checkedName = this.newName;
            this.checkedCity = this.newCity;
            this.checkedWebsite = this.newWebsite;
        } finally {
            this.loading = false;
        }
    }

    get hasRows() {
        return (this.rows || []).length > 0;
    }

    // True when the input moved after the last check: the save handler must check again.
    get needsCheck() {
        return (
            this.newName &&
            (this.checkedName !== this.newName ||
                this.checkedCity !== this.newCity ||
                this.checkedWebsite !== this.newWebsite)
        );
    }

    async saveCustomer() {
        if (!this.newName) {
            this.saveError = 'Type a customer name first.';
            return;
        }
        if (this.needsCheck) {
            await this.runCheck();
        }
        this.saveError = null;
        const fields = {
            [NAME_FIELD.fieldApiName]: this.newName,
        };
        if (this.newCity) {
            fields[CITY_FIELD.fieldApiName] = this.newCity;
        }
        if (this.newWebsite) {
            fields[WEBSITE_FIELD.fieldApiName] = this.newWebsite;
        }
        const recordInput = { apiName: ACCOUNT_OBJECT.objectApiName, fields };
        try {
            const created = await createRecord(recordInput);
            this.savedId = created?.result?.record?.id;
            this.savedName = this.newName;
            this.checkState = 'Saved — the probable-duplicate list above was shown BEFORE the save.';
        } catch (e) {
            this.savedId = null;
            this.saveError = e?.message || 'The customer could not be saved.';
        }
    }
}
