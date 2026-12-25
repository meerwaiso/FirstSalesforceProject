import { LightningElement, api, track } from 'lwc';
import getOverview from '@salesforce/apex/RecallOverviewController.overview';

/**
 * SCRUM-564 AC13: management/authority overview on the Recall record page —
 * affected customers/devices, informed, finished, and the overdue list.
 * Data: RecallOverviewController.overview (rollup counts + overdue rows).
 * Placement (FlexiPage) is an org step (devops), not repo metadata.
 */
export default class RecallOverview extends LightningElement {
    @api recordId;
    @track overview;
    error;

    connectedCallback() {
        getOverview({ recallId: this.recordId })
            .then((result) => {
                this.overview = result;
            })
            .catch((error) => {
                this.error = error && error.body ? error.body.message : error.message;
            });
    }

    get hasOverdue() {
        return this.overview && this.overview.overdue && this.overview.overdue.length > 0;
    }

    get overdueColumns() {
        return [
            { label: 'Kunde', fieldName: 'accountName' },
            { label: 'Frist', fieldName: 'deadlineAt', type: 'date' },
            { label: 'Verantwortlich', fieldName: 'ownerName' }
        ];
    }

    get overdueRows() {
        return this.hasOverdue ? this.overview.overdue : [];
    }
}
