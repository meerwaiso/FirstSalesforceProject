import { LightningElement, api, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getOpenRecalls from '@salesforce/apex/RecallCaseController.openRecallsForCase';
import createContact from '@salesforce/apex/RecallCaseController.createContact';

const CHANNELS = [
    { label: 'Telefon', value: 'Telefon' },
    { label: 'Email', value: 'Email' },
    { label: 'Besuch', value: 'Besuch' },
    { label: 'Brief', value: 'Brief' },
    { label: 'Sonstiges', value: 'Sonstiges' }
];

/**
 * SCRUM-564 AC12: the service colleague sees the recalls of the case
 * account right in the case and records the customer contact here.
 * Data + guard: RecallCaseController (AC15 via RecallEntryGuard).
 * Placement (FlexiPage) is an org step (devops), not repo metadata.
 */
export default class CaseRecallPanel extends LightningElement {
    @api recordId;
    @track recalls = [];
    @track selectedRecall;
    @track showForm = false;
    channel = 'Telefon';
    personConfirmed = false;
    statement = '';
    error;

    connectedCallback() {
        this.load();
    }

    load() {
        getOpenRecalls({ caseId: this.recordId })
            .then((result) => {
                // severityIsDanger is a view-model flag (the Apex wrapper only
                // carries the raw picklist value).
                this.recalls = (result || []).map((r) => ({
                    ...r,
                    severityIsDanger: r.severity === 'Gefahr_fuer_Personen'
                }));
            })
            .catch((error) => {
                this.error = error && error.body ? error.body.message : error.message;
            });
    }

    get channels() {
        return CHANNELS;
    }

    get hasRecalls() {
        return this.recalls && this.recalls.length > 0;
    }

    handlePick(event) {
        const rowId = event.currentTarget.dataset.rowId;
        this.selectedRecall = this.recalls.find((r) => r.recallCustomerId === rowId);
        this.showForm = true;
    }

    handleChannelChange(event) {
        this.channel = event.detail.value;
    }

    handleConfirmedChange(event) {
        this.personConfirmed = event.target.checked;
    }

    handleStatementChange(event) {
        this.statement = event.target.value;
    }

    handleCancel() {
        this.showForm = false;
    }

    handleSave() {
        createContact({
            recallCustomerId: this.selectedRecall.recallCustomerId,
            channel: this.channel,
            personConfirmed: this.personConfirmed,
            statement: this.statement
        })
            .then((message) => {
                this.showForm = false;
                this.statement = '';
                this.personConfirmed = false;
                this.dispatchEvent(
                    new ShowToastEvent({ title: 'Erfasst', message: message, variant: 'success' })
                );
                this.load();
            })
            .catch((error) => {
                this.error = error && error.body ? error.body.message : error.message;
            });
    }
}
