import { LightningElement } from 'lwc';
import getReport from '@salesforce/apex/TrainingReportController.getReport';

/** Letzter abgeschlossener Monat als YYYY-MM (Design-Default). */
function lastClosedMonth() {
    const now = new Date();
    const d = new Date(now.getFullYear(), now.getMonth() - 1, 1);
    return d.getFullYear() + '-'
        + String(d.getMonth() + 1).padStart(2, '0');
}

/**
 * [SCRUM-581] Monatsreport-Dashboard (AC1-AC4): Fuellgrade pro Termin
 * plus Kurs-Rollup, No-Show-Zaehler, Trainings- und
 * Stornogebuehren-Umsatz getrennt (AC3), Gap-Liste account-level
 * (AC4). Das Zugriffs-Gate (AC5, PS-Mitgliedschaft) sitzt im
 * Controller - das LWC zeigt nur an, was der Controller zurueckgibt
 * (580-Muster).
 */
export default class MonthlyTrainingReport extends LightningElement {
    state = 'LOADING';
    message = '';
    yearMonth = lastClosedMonth();
    fillByDate = [];
    fillByCourse = [];
    noShowCount = 0;
    trainingRevenue = 0;
    feeRevenue = 0;
    gapList = [];

    connectedCallback() {
        this.load();
    }

    get isLoading() {
        return this.state === 'LOADING';
    }

    get hasAccess() {
        return this.state === 'OK';
    }

    get hasCourseRollup() {
        return this.fillByCourse.length > 0;
    }

    get gapListEmpty() {
        return this.gapList.length === 0;
    }

    handleChange(event) {
        this.yearMonth = event.target.value;
        this.load();
    }

    async load() {
        this.state = 'LOADING';
        try {
            const res = await getReport({ yearMonth: this.yearMonth });
            if (!res || res.status !== 'OK') {
                this.state = res && res.status ? res.status : 'ERROR';
                this.message = res && res.message ? res.message : '';
                return;
            }
            this.fillByDate = (res.fillByDate || []).map(
                (r) => Object.assign({}, r, {
                    rowKey: String(r.dateLabel) + '|' + String(r.courseTitle)
                }));
            this.fillByCourse = (res.fillByCourse || []).map(
                (r) => Object.assign({}, r, {
                    rowKey: String(r.courseTitle)
                }));
            this.noShowCount = res.noShowCount || 0;
            this.trainingRevenue = res.trainingRevenue || 0;
            this.feeRevenue = res.feeRevenue || 0;
            this.gapList = (res.gapList || []).map(
                (r) => Object.assign({}, r, {
                    rowKey: String(r.accountName) + '|' + String(r.modelName)
                }));
            this.state = 'OK';
        } catch (e) {
            this.state = 'ERROR';
            this.message = e && e.body && e.body.message
                ? e.body.message
                : String(e);
        }
    }
}