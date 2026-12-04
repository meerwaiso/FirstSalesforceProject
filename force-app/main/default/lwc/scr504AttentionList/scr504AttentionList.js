import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getAttentionList from '@salesforce/apex/SCRUM504LastContactController.getAttentionList';

/**
 * SCRUM-504: Liste „meine Kunden mit Handlungsbedarf" (Design #9).
 * Table: Kunde | Letzter Kontakt | Kanal | Von | Tage. Row click → Account record.
 * Sorting comes from the Apex controller (AC6) — no client re-sort.
 * States: OK (+ empty state) / NO_ACCESS (AC8) / ERROR.
 */
export default class Scr504AttentionList extends NavigationMixin(LightningElement) {
    state = 'LOADING'; // LOADING | OK | NO_ACCESS | ERROR
    rows = [];
    errorMessage = '';

    connectedCallback() {
        this.load();
    }

    async load() {
        try {
            const res = await getAttentionList();
            if (res.status === 'NO_ACCESS') {
                this.state = 'NO_ACCESS';
                return;
            }
            this.rows = (res.rows || []).map((r) => ({
                accountId: r.accountId,
                name: r.name,
                channelLabelDisplay: r.channelLabel || '',
                byName: r.byName || '',
                dateDisplay: this.formatDate(r.date),
                daysSinceDisplay: r.daysSince === null || r.daysSince === undefined
                    ? '—'
                    : String(r.daysSince)
            }));
            this.state = 'OK';
        } catch (e) {
            this.state = 'ERROR';
            this.errorMessage = e && e.body && e.body.message ? e.body.message : String(e);
        }
    }

    formatDate(iso) {
        if (!iso) {
            return '—';
        }
        const parts = iso.split('-');
        return parts.length === 3 ? `${parts[2]}.${parts[1]}.${parts[0]}` : iso;
    }

    get isLoading() {
        return this.state === 'LOADING';
    }

    get hasRows() {
        return this.state === 'OK' && this.rows.length > 0;
    }

    get isEmpty() {
        return this.state === 'OK' && this.rows.length === 0;
    }

    get isNoAccess() {
        return this.state === 'NO_ACCESS';
    }

    get isError() {
        return this.state === 'ERROR';
    }

    handleAccountClick(event) {
        const accountId = event.currentTarget.dataset.accountid;
        if (!accountId) {
            return;
        }
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: accountId, objectApiName: 'Account', actionName: 'view' }
        });
    }
}
