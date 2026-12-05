import { LightningElement, api } from 'lwc';
import getLastContact from '@salesforce/apex/SCRUM504LastContactController.getLastContact';

/**
 * SCRUM-504: „Letzter Kontakt" widget for the Account record page.
 * Four clearly separated states (Design #8): DATA / NEVER (AC3, never contacted)
 * / NO_ACCESS (AC8 — user without the Permission Set) / ERROR.
 */
export default class Scr504LastContact extends LightningElement {
    @api recordId;

    state = 'LOADING'; // LOADING | OK | NEVER | NO_ACCESS | ERROR
    data = null;
    errorMessage = '';

    connectedCallback() {
        this.load();
    }

    async load() {
        if (!this.recordId) {
            this.state = 'ERROR';
            this.errorMessage = 'Kein Account im Seitenkontext.';
            return;
        }
        try {
            const res = await getLastContact({ accountId: this.recordId });
            if (res.status === 'NO_ACCESS') {
                this.state = 'NO_ACCESS';
                return;
            }
            if (res.status !== 'OK') {
                this.state = 'ERROR';
                this.errorMessage = 'Account nicht gefunden.';
                return;
            }
            this.data = res;
            this.state = res.neverContacted ? 'NEVER' : 'OK';
        } catch (e) {
            this.state = 'ERROR';
            this.errorMessage = e && e.body && e.body.message ? e.body.message : String(e);
        }
    }

    get isLoading() {
        return this.state === 'LOADING';
    }

    get isData() {
        return this.state === 'OK';
    }

    get isNever() {
        return this.state === 'NEVER';
    }

    get isNoAccess() {
        return this.state === 'NO_ACCESS';
    }

    get isError() {
        return this.state === 'ERROR';
    }

    get dateDisplay() {
        if (!this.data || !this.data.date) {
            return '';
        }
        const parts = this.data.date.split('-');
        return parts.length === 3 ? `${parts[2]}.${parts[1]}.${parts[0]}` : this.data.date;
    }

    get channelDisplay() {
        return this.data && this.data.channelLabel ? this.data.channelLabel : '';
    }

    get byDisplay() {
        return this.data && this.data.byName ? this.data.byName : '';
    }

    // needsAttention is true for never-contacted accounts by definition (AC2/AC6),
    // so the same getter serves the OK and the NEVER state.
    get showAttentionBadge() {
        return Boolean(this.data && this.data.needsAttention);
    }
}
