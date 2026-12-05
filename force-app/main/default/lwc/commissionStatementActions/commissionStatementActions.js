import { LightningElement, api } from 'lwc';
import getStatement from '@salesforce/apex/CommissionApprovalController.getStatement';
import approveStatement from '@salesforce/apex/CommissionApprovalController.approve';
import regenerateStatement from '@salesforce/apex/CommissionApprovalController.regenerate';

/**
 * SCRUM-507 (AC9, AC12): the two actions on a commission statement record.
 *
 * The buttons are RENDERED from what the controller says the running user may
 * do (canApprove / canRegenerate), but that is presentation only — both Apex
 * methods re-check the permission set server-side, and the engine re-checks the
 * status lock. A user who tampers with the client still gets rejected.
 *
 * States: LOADING | OK | NO_ACCESS | NOT_FOUND | ERROR (house pattern SCRUM-504).
 */
export default class CommissionStatementActions extends LightningElement {
    @api recordId;

    state = 'LOADING';
    statement = null;
    errorMessage = '';
    actionMessage = '';
    _actionMessageClass = 's-success';
    busy = false;

    connectedCallback() {
        this.load();
    }

    async load() {
        if (!this.recordId) {
            this.state = 'ERROR';
            this.errorMessage = 'Keine Abrechnungs-ID übergeben.';
            return;
        }
        this.state = 'LOADING';
        try {
            const res = await getStatement({ statementId: this.recordId });
            if (res.status === 'NO_ACCESS') {
                this.state = 'NO_ACCESS';
                return;
            }
            if (res.status === 'NOT_FOUND') {
                this.state = 'NOT_FOUND';
                return;
            }
            this.statement = {
                name: res.name,
                teamName: res.teamName || 'Ohne Team',
                periodDisplay: this.monthLabel(res.periodMonth),
                statusLabel: this.statusLabel(res.statusCode),
                totalDisplay: this.money(res.total),
                approved: res.approved === true,
                canApprove: res.canApprove === true,
                canRegenerate: res.canRegenerate === true
            };
            this.state = 'OK';
        } catch (e) {
            this.state = 'ERROR';
            this.errorMessage = this.messageOf(e);
        }
    }

    async run(action, label) {
        this.busy = true;
        this.actionMessage = '';
        try {
            const res = await action({ statementId: this.recordId });
            if (res.status === 'OK') {
                this.actionMessage = res.message || label + ' abgeschlossen.';
                this._actionMessageClass = 's-success';
                await this.load();
            } else {
                this.actionMessage = res.message || label + ' fehlgeschlagen.';
                this._actionMessageClass = 's-error';
            }
        } catch (e) {
            // A rejected write is the EXPECTED outcome on a locked statement
            // (AC9) — it is reported, not swallowed and not shown as a crash.
            this.actionMessage = this.messageOf(e);
            this._actionMessageClass = 's-error';
        } finally {
            this.busy = false;
        }
    }

    handleApproveClick() {
        return this.run(approveStatement, 'Freigeben');
    }

    handleRegenerateClick() {
        return this.run(regenerateStatement, 'Neu berechnen');
    }

    handleLoadClick() {
        return this.load();
    }

    statusLabel(code) {
        if (code === 'Approved') {
            return 'Freigegeben';
        }
        if (code === 'Draft') {
            return 'Entwurf';
        }
        return code || '—';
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

    monthLabel(iso) {
        if (!iso) {
            return '—';
        }
        const parts = String(iso).split('-');
        return parts.length === 3 ? `${parts[2]}.${parts[1]}` : String(iso);
    }

    messageOf(e) {
        if (e && e.body && e.body.message) {
            return e.body.message;
        }
        return e ? String(e) : 'Unbekannter Fehler';
    }

    get isLoading() {
        return this.state === 'LOADING';
    }

    get isReady() {
        return this.state === 'OK' && this.statement !== null;
    }

    get isNoAccess() {
        return this.state === 'NO_ACCESS';
    }

    get isNotFound() {
        return this.state === 'NOT_FOUND';
    }

    get isError() {
        return this.state === 'ERROR';
    }

    get isApproved() {
        return this.isReady && this.statement.approved;
    }

    get hasActions() {
        return this.isReady && (this.statement.canApprove || this.statement.canRegenerate);
    }

    // The whole class list lives here: LWC interpolates a single expression in
    // an attribute, but does NOT mix static text with `{expr}` inside one
    // attribute — `class="s-var-top {actionMessageClass}"` renders literally.
    get actionMessageClass() {
        return `s-var-top ${this._actionMessageClass}`;
    }
}
