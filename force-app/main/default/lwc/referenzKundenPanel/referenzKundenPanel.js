import { LightningElement, api } from 'lwc';
import getAvailableReferences from '@salesforce/apex/ReferenzAnfrageController.getAvailableReferences';
import requestReference from '@salesforce/apex/ReferenzAnfrageController.requestReference';
import getMyRequests from '@salesforce/apex/ReferenzAnfrageController.getMyRequests';
import getContactData from '@salesforce/apex/ReferenzAnfrageController.getContactData';

// SCRUM-558 Nebenbefund: API-Werte durch Picklist-Labels ersetzen
// (Labels exakt aus Referenzart__c.field-meta.xml; Report rendert sie ebenfalls).
const REFERENZART_LABELS = {
    Telefon: 'Telefonat',
    Besuch: 'Vor-Ort-Besuch',
    Nur_Nennung: 'Nur namentliche Nennung'
};

/**
 * [SCRUM-555] Referenz-Panel auf der Opportunity (Haus discountApprovalPanel:
 * Zustand rein aus Apex-Aufrufen, kein networkidle/DOM-Timer).
 * AC4: gleiche Branche zuerst; AC5: eigene Anfragen + Status;
 * AC8: Kontaktdaten nur nach Zusage, bei nachtraeglicher Beschwerde
 * Warnung statt Daten. Lightning-Platzierung (App Builder) = Org-Schritt.
 */
export default class ReferenzKundenPanel extends LightningElement {
    @api recordId; // Opportunity Id

    loading = true;
    busy = false;
    error = '';
    message = '';
    oppName = '';
    references = [];
    myRequests = [];
    contact = null;

    async connectedCallback() {
        await this.reload();
    }

    async reload() {
        this.loading = true;
        this.error = '';
        try {
            const res = await getAvailableReferences({ opportunityId: this.recordId });
            this.oppName = res.opportunityName || '';
            this.references = (res.references || []).map((r) => ({
                ...r,
                gueltigBisLabel: r.gueltigBis ? new Date(r.gueltigBis).toLocaleDateString() : '',
                referenzartLabel: REFERENZART_LABELS[r.referenzart] || r.referenzart || '',
            }));
            this.myRequests = await getMyRequests({ opportunityId: this.recordId });
        } catch (e) {
            this.error = this.prettyError(e);
        } finally {
            this.loading = false;
        }
    }

    async onRequest(e) {
        const accountId = e.currentTarget.dataset.accountid;
        this.busy = true;
        this.message = '';
        try {
            const res = await requestReference({
                opportunityId: this.recordId,
                accountId,
            });
            this.message = res.message;
            if (res.success) {
                await this.reload();
            }
        } catch (e) {
            this.error = this.prettyError(e);
        } finally {
            this.busy = false;
        }
    }

    async onContact(e) {
        const requestId = e.currentTarget.dataset.requestid;
        this.message = '';
        this.error = '';
        this.contact = null;
        try {
            this.contact = await getContactData({ requestId });
            if (this.contact && this.contact.referenzart) {
                this.contact.referenzartLabel =
                    REFERENZART_LABELS[this.contact.referenzart] || this.contact.referenzart;
            }
        } catch (e) {
            this.error = this.prettyError(e);
        }
    }

    get hasReferences() {
        return this.references.length > 0;
    }

    get hasRequests() {
        return this.myRequests.length > 0;
    }

    prettyError(e) {
        return e && e.body && e.body.message ? e.body.message : String(e);
    }
}