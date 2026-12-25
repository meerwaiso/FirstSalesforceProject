import { LightningElement, api, wire } from 'lwc';
import getVorschlaege from '@salesforce/apex/EinsatzVorschlagService.getVorschlaege';

/**
 * SCRUM-565: Vorschlagsliste fuer die Disposition auf der Einsatz-Record-Seite.
 * Rein suggestiv (D3): Ranking "kennt den Kunden" absteigend, dann freie Zeit
 * absteigend, Tie-Break User-Id aufsteigend. Die Disposition setzt
 * Techniker__c manuell; das Gate prueft beim Speichern.
 * Placement (FlexiPage) = Org-Step 3.
 */
export default class EinsatzVorschlag extends LightningElement {
    @api recordId;

    vorschlaege;
    error;
    isLoading = false;

    connectedCallback() {
        this.ladeVorschlaege();
    }

    ladeVorschlaege() {
        if (!this.recordId) {
            this.error = 'Kein Einsatz-contex (recordId fehlt).';
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        getVorschlaege({ einsatzId: this.recordId })
            .then((result) => {
                this.vorschlaege = result;
                this.isLoading = false;
            })
            .catch((error) => {
                this.error = error.body ? error.body.message : error;
                this.isLoading = false;
            });
    }

    get hasVorschlaege() {
        return Array.isArray(this.vorschlaege) && this.vorschlaege.length > 0;
    }
}
