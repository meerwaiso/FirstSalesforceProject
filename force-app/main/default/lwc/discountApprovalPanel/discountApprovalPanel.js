import { LightningElement, api } from 'lwc';
import loadRequest from '@salesforce/apex/DiscountApprovalController.load';
import decideRequest from '@salesforce/apex/DiscountApprovalController.decide';

/**
 * [SCRUM-509] Freigabe-Panel auf dem Discount_Request__c-Record (house pattern
 * betreuungsuebergabe: Zustand rein aus Apex-Aufrufen, kein networkidle/DOM-Timer).
 * Zeigt AC7-Payload (Chance, Rabatt, Grund, Ohne-Rabatt-Ansicht, Historie) und,
 * wenn canDecide, Approve/Reject mit Kommentar ueber DiscountApprovalController.
 */
export default class DiscountApprovalPanel extends LightningElement {
    @api recordId;

    data = null;
    loading = true;
    busy = false;
    error = '';
    comment = '';

    async connectedCallback() {
        await this.reload();
    }

    async reload() {
        this.loading = true;
        this.error = '';
        try {
            const res = await loadRequest({ requestId: this.recordId });
            const names = res.names || {};
            res.entries = (res.entries || []).map((e) => ({
                ...e,
                actorName: e.Actor__c ? names[e.Actor__c] : 'System',
                when: e.CreatedDate
            }));
            this.data = {
                ...res,
                request: res.request,
                oppName: res.opportunity ? res.opportunity.Name : '',
                discountPct: res.request ? res.request.Requested_Discount_Pct__c : '',
                reason: res.request ? res.request.Reason__c : '',
                status: res.request ? res.request.Status__c : '',
                level: res.request ? res.request.Current_Level__c : '',
                approverName: res.request && res.request.Current_Approver__c
                    ? names[res.request.Current_Approver__c] : '-',
                withoutDiscount: res.withoutDiscountAmount != null
                    ? res.withoutDiscountAmount.toLocaleString(undefined, { maximumFractionDigits: 2 })
                    : '-'
            };
        } catch (err) {
            this.error = (err && err.body && err.body.message) ? err.body.message : String(err);
        } finally {
            this.loading = false;
        }
    }

    get canDecide() {
        return !!(this.data && this.data.canDecide);
    }

    onCommentChange(event) {
        this.comment = event.target.value;
    }

    async onApprove() { await this.decide(true); }
    async onReject() { await this.decide(false); }

    async decide(approve) {
        this.busy = true;
        this.error = '';
        try {
            await decideRequest({
                requestId: this.recordId,
                approve: approve,
                comment: this.comment || null
            });
            this.comment = '';
            await this.reload();
        } catch (err) {
            this.error = (err && err.body && err.body.message) ? err.body.message : String(err);
        } finally {
            this.busy = false;
        }
    }
}
