import { LightningElement } from 'lwc';
import getMeineEinsaetze from '@salesforce/apex/EinsatzVorschlagService.getMeineEinsaetze';

/**
 * SCRUM-565: Technikersicht — eigene Einsätze von heute bis +7 Tage mit
 * Kunde, Adresse, Ansprechpartner, Geraeten und Problem-Beschreibung.
 * Name ohne Umlaut (meineEinsaetze): Repo hat keine Umlaut-LWC-Ordner
 * (Haus-Shape betreuungsuebergabe). Placement (App-Page/Utility Bar) = Org-Step 3.
 */
export default class MeineEinsaetze extends LightningElement {
    einsaetze;
    error;
    isLoading = false;

    connectedCallback() {
        this.isLoading = true;
        getMeineEinsaetze()
            .then((result) => {
                this.einsaetze = result;
                this.isLoading = false;
            })
            .catch((error) => {
                this.error = error.body ? error.body.message : error;
                this.isLoading = false;
            });
    }

    get hatEinsaetze() {
        return Array.isArray(this.einsaetze) && this.einsaetze.length > 0;
    }
}
