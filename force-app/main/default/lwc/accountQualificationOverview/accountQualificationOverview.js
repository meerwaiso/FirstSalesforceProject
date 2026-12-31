import { LightningElement, api } from 'lwc';
import getOverview from '@salesforce/apex/QualificationOverviewController.getOverview';

/**
 * [SCRUM-580] Account-gebundene Qualifikationsübersicht (Pro-Kunde-
 * Anzeige): Kopfzeilen pro Device_Model (Anzahl aktuell qualifizierter
 * Personen, Lücken-Flag) plus Personenzeilen (Name, Modell, gültig
 * von/bis, Aktiv/Abgelaufen). Zugriffs-Gate (Owner / FLS 575-Viewer+
 * 574-Mgmt / verweigert) sitzt im Controller - das LWC zeigt nur an,
 * was der Controller zurückgibt.
 */
export default class AccountQualificationOverview extends LightningElement {
    @api recordId;

    state = 'LOADING';
    models = [];
    persons = [];
    message = '';

    connectedCallback() {
        this.load();
    }

    async load() {
        if (!this.recordId) {
            this.state = 'NO_ACCESS';
            this.message = 'Kein Account übergeben.';
            return;
        }
        this.state = 'LOADING';
        try {
            const res = await getOverview({ accountId: this.recordId });
            if (!res || res.status !== 'OK') {
                this.state = res && res.status ? res.status : 'ERROR';
                this.message = res && res.message ? res.message : '';
                return;
            }
            this.models = res.models || [];
            this.persons = res.persons || [];
            this.state = 'OK';
        } catch (e) {
            this.state = 'ERROR';
            this.message = e && e.body && e.body.message
                ? e.body.message
                : String(e);
        }
    }
}