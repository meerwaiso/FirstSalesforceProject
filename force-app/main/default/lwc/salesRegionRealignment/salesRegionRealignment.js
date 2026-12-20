import { LightningElement, api } from 'lwc';
import startPreview from '@salesforce/apex/RealignmentController.startPreview';
import retryErrors from '@salesforce/apex/RealignmentController.retryErrors';

/**
 * [SCRUM-547] Sales-Regionsumplanung als Quick Action auf dem Plan-Record
 * (SalesRegionRealignment__c) — House-Muster betreuungsuebergabe (SCRUM-410):
 * ScreenAction, Zustand kommt rein aus den Apex-Aufrufen.
 *
 * Zwei Aktionen (ADR-6): „Vorschau berechnen“ (Guard Entwurf liegt im
 * Controller) und „Fehler wiederholen“ (Fehler-Zeilen -> Vorgesehen +
 * Executor). Die Freigabe ist bewusst KEIN Button: der Manager setzt
 * Status__c = „Freigegeben“ über den Standard-Record, VR-1 erzwingt das
 * Wirksamkeitsdatum.
 */
export default class SalesRegionRealignment extends LightningElement {
    /** Id des Plan-Records, auf dem die Aktion geöffnet wurde. */
    @api recordId;

    busy = false;
    message = '';
    error = '';

    get hasRecord() {
        return Boolean(this.recordId);
    }

    async handlePreview() {
        this.busy = true;
        this.error = '';
        this.message = '';
        try {
            await startPreview({ planId: this.recordId });
            this.message =
                'Vorschau gestartet. Die betroffenen Kunden erscheinen im ' +
                'verwandten Listen-Tab „Betroffene Kunden“ — bis zur ' +
                'Freigabe ändert sich nichts.';
        } catch (e) {
            this.error = this.errorMessage(e);
        }
        this.busy = false;
    }

    async handleRetry() {
        this.busy = true;
        this.error = '';
        this.message = '';
        try {
            await retryErrors({ planId: this.recordId });
            this.message =
                'Wiederholung gestartet: Die Fehler-Zeilen stehen wieder auf ' +
                '„Vorgesehen“ und der Executor läuft erneut.';
        } catch (e) {
            this.error = this.errorMessage(e);
        }
        this.busy = false;
    }

    errorMessage(e) {
        return (e && e.body && e.body.message) || String(e);
    }
}