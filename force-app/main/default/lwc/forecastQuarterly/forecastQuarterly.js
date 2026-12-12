import { LightningElement } from 'lwc';
import getTeamForecast from '@salesforce/apex/ForecastQuarterlyController.getTeamForecast';
import saveOverride from '@salesforce/apex/ForecastQuarterlyController.saveOverride';
import USER_ID from '@salesforce/user/Id';

const CURRENCY = new Intl.NumberFormat('de-DE', { maximumFractionDigits: 0 });

/**
 * [SCRUM-527] Quartals-Forecast-UEbersicht (ADR-7).
 *
 * Der Team-Feed ist die einzige Quelle: eine Zeile je User x Quartal. Der
 * Rep sieht nur eigene Zeilen (Owner), der Manager eigene Rollups + Subtree-
 * Zeilen (Shares aufwaerts) — Sharing filtert serverseitig, die LWC kennt
 * keine Kettenlogik. Override-Button nur auf Rep-Zeilen (nicht eigene);
 * der Controller + ForecastLineTrigger pruefen PS, Subtree und Grund
 * serverseitig erneut.
 *
 * Platzierung (App-Page/Tab) ist ein Org-Schritt (App Builder) — House-
 * Regel: nie im Quellcode.
 */
export default class ForecastQuarterly extends LightningElement {
    rows = [];
    loading = true;
    noAccess = false;
    showOverrideForm = false;
    errorMessage = '';
    selectedLineId = null;
    overrideAmount = '';
    overrideReason = '';

    connectedCallback() {
        this.load();
    }

    load() {
        this.loading = true;
        this.errorMessage = '';
        getTeamForecast()
            .then((result) => {
                if (result.status === 'NO_ACCESS') {
                    this.noAccess = true;
                    this.loading = false;
                    return;
                }
                this.noAccess = false;
                this.rows = (result.lines || []).map((line) => ({
                    key: line.Id,
                    lineId: line.Id,
                    quarter: line.Quarter_Key__c,
                    subjectType: line.Subject_Type__c,
                    won: this.fmt(line.Won_Amount__c),
                    committed: this.fmt(line.Committed_Amount__c),
                    override:
                        line.Override_Committed_Amount__c == null
                            ? '–'
                            : this.fmt(line.Override_Committed_Amount__c),
                    bestCase: this.fmt(line.Best_Case_Amount__c),
                    reason: line.Override_Reason__c || '',
                    canOverride:
                        line.Subject_Type__c === 'Rep' &&
                        line.Subject__c !== USER_ID
                }));
                this.loading = false;
            })
            .catch((error) => {
                this.errorMessage = this.reduceError(error);
                this.loading = false;
            });
    }

    fmt(value) {
        return value == null ? '0' : CURRENCY.format(value);
    }

    openOverride(event) {
        this.selectedLineId = event.currentTarget.dataset.lineid;
        this.overrideAmount = '';
        this.overrideReason = '';
        this.errorMessage = '';
        this.showOverrideForm = true;
    }

    closeOverride() {
        this.showOverrideForm = false;
    }

    onAmountChange(event) {
        this.overrideAmount = event.target.value;
    }

    onReasonChange(event) {
        this.overrideReason = event.target.value;
    }

    submitOverride() {
        const amount =
            this.overrideAmount === '' || this.overrideAmount == null
                ? null
                : Number(this.overrideAmount);
        saveOverride({
            lineId: this.selectedLineId,
            amount: amount,
            reason: this.overrideReason
        })
            .then(() => {
                this.showOverrideForm = false;
                this.load();
            })
            .catch((error) => {
                this.errorMessage = this.reduceError(error);
            });
    }

    reduceError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return String(error);
    }
}