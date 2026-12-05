import { LightningElement } from 'lwc';
import getOverview from '@salesforce/apex/CommissionFinanceOverviewController.getOverview';

const MONTH_NAMES = [
    'Jan',
    'Feb',
    'Mär',
    'Apr',
    'Mai',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Okt',
    'Nov',
    'Dez'
];

/**
 * SCRUM-507 (AC11, ADR-7): commission per team per month for the last 12
 * months, with the delta to the previous month.
 *
 * The delta cannot come from a report — a report has no previous-period
 * reference across rows — which is why ADR-7 puts this in Apex. The controller
 * runs `with sharing`, so a user who may see no statement gets an empty result
 * rather than another team's figures; that empty result is rendered as the
 * empty state below and is NOT an error.
 *
 * States: LOADING | OK | NO_ACCESS | ERROR (house pattern SCRUM-504).
 */
export default class CommissionFinanceOverview extends LightningElement {
    state = 'LOADING';
    monthHeaders = [];
    teamRows = [];
    errorMessage = '';

    connectedCallback() {
        this.load();
    }

    async load() {
        this.state = 'LOADING';
        try {
            const res = await getOverview();
            if (res.status === 'NO_ACCESS') {
                this.state = 'NO_ACCESS';
                return;
            }
            const rows = res.rows || [];
            this.monthHeaders = this.buildHeaders(rows);
            this.teamRows = this.buildTeamRows(rows);
            this.state = 'OK';
        } catch (e) {
            this.state = 'ERROR';
            this.errorMessage = this.messageOf(e);
        }
    }

    /** One column per month that actually occurs, oldest first. */
    buildHeaders(rows) {
        const seen = new Map();
        rows.forEach((r) => {
            if (!seen.has(r.month)) {
                seen.set(r.month, r.month);
            }
        });
        return Array.from(seen.keys())
            .sort()
            .map((month) => ({ key: month, label: this.monthLabel(month) }));
    }

    /** One row per team; cells are aligned to the header months, gaps stay blank. */
    buildTeamRows(rows) {
        const months = this.buildHeaders(rows).map((h) => h.key);
        const byTeam = new Map();
        rows.forEach((r) => {
            if (!byTeam.has(r.team)) {
                byTeam.set(r.team, new Map());
            }
            byTeam.get(r.team).set(r.month, r);
        });

        return Array.from(byTeam.keys())
            .sort()
            .map((team) => ({
                key: team,
                team,
                cells: months.map((month) => {
                    const row = byTeam.get(team).get(month);
                    return {
                        key: `${team}-${month}`,
                        totalDisplay: row ? this.money(row.total) : '—',
                        deltaDisplay: row ? this.delta(row.delta) : '',
                        deltaClass: row ? this.deltaClass(row.delta) : 's-delta-none'
                    };
                })
            }));
    }

    monthLabel(iso) {
        if (!iso) {
            return '—';
        }
        const parts = String(iso).split('-');
        if (parts.length !== 3) {
            return String(iso);
        }
        const index = Number(parts[1]) - 1;
        const name = index >= 0 && index < 12 ? MONTH_NAMES[index] : parts[1];
        return `${name} ${parts[0].slice(2)}`;
    }

    money(value) {
        if (value === null || value === undefined) {
            return '—';
        }
        const n = Number(value);
        if (Number.isNaN(n)) {
            return String(value);
        }
        return n.toLocaleString('de-DE', {
            minimumFractionDigits: 2,
            maximumFractionDigits: 2
        });
    }

    /** The first month of the window has no predecessor — shown as a dash, not 0. */
    delta(value) {
        if (value === null || value === undefined) {
            return '—';
        }
        const n = Number(value);
        if (Number.isNaN(n)) {
            return '';
        }
        const sign = n > 0 ? '+' : '';
        return `(${sign}${this.money(n)})`;
    }

    deltaClass(value) {
        if (value === null || value === undefined || Number(value) === 0) {
            return 's-delta-none';
        }
        return Number(value) < 0 ? 's-delta-down' : 's-delta-up';
    }

    messageOf(e) {
        if (e && e.body && e.body.message) {
            return e.body.message;
        }
        return e ? String(e) : 'Unbekannter Fehler';
    }

    handleLoadClick() {
        return this.load();
    }

    get isLoading() {
        return this.state === 'LOADING';
    }

    get hasTeams() {
        return this.state === 'OK' && this.teamRows.length > 0;
    }

    get isEmpty() {
        return this.state === 'OK' && this.teamRows.length === 0;
    }

    get isNoAccess() {
        return this.state === 'NO_ACCESS';
    }

    get isError() {
        return this.state === 'ERROR';
    }
}
