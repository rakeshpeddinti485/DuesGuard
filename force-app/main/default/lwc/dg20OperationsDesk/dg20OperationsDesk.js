import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import allowedOperations from '@salesforce/apex/DG20WorkController.allowedOperations';
import enqueue from '@salesforce/apex/DG20WorkController.enqueue';
import recent from '@salesforce/apex/DG20WorkController.recent';

const ACTIONS = {
    ALLOCATE: 'Allocate cleared payment (FIFO)',
    REVERSE: 'Reverse supported non-statutory payment',
    INTEREST: 'Recalculate statutory invoice interest',
    ROLLUP: 'Refresh buyer balances',
    OPEN_RECOVERY: 'Open overdue invoice recovery case',
    REFRESH_RECOVERY: 'Refresh recovery case summary',
    POST_WRITEOFF: 'Post independently reviewed principal write-off'
};
const CREATE = [
    { label: 'Buyer', value: 'Account' },
    { label: 'Purchase order', value: 'Purchase_Order__c' },
    { label: 'Invoice', value: 'Invoice__c' },
    { label: 'Payment', value: 'payment__c' },
    { label: 'Follow-up log', value: 'Follow_up_Log__c' }
];
const COLUMNS = [
    { label: 'Request', fieldName: 'Name' },
    { label: 'Operation', fieldName: 'Operation__c' },
    { label: 'State', fieldName: 'State__c' },
    { label: 'Outcome', fieldName: 'Outcome__c', wrapText: true },
    { label: 'Created', fieldName: 'CreatedDate', type: 'date' }
];
export default class Dg20OperationsDesk extends NavigationMixin(LightningElement) {
    @api recordId;
    @api objectApiName;
    createType = 'Account';
    operation = '';
    target = '';
    reason = '';
    reviewedAmount = null;
    options = [];
    rows = [];
    columns = COLUMNS;
    busy = false;
    error = '';
    createOptions = CREATE;
    async connectedCallback() {
        this.target = this.recordId || '';
        await this.load();
    }
    get hasOperations() { return this.options.length > 0; }
    get isWriteoff() { return this.operation === 'POST_WRITEOFF'; }
    get needsReason() { return ['POST_WRITEOFF', 'REVERSE'].includes(this.operation); }
    get disableSubmit() { return this.busy || !this.operation || !this.inputTarget; }
    get inputTarget() { return this.target || this.recordId || ''; }
    changeCreate(e) { this.createType = e.detail.value; }
    changeOperation(e) { this.operation = e.detail.value; }
    changeTarget(e) { this.target = e.target.value; }
    changeReason(e) { this.reason = e.target.value; }
    changeAmount(e) { this.reviewedAmount = e.target.value; }
    openNew() {
        this[NavigationMixin.Navigate]({ type: 'standard__objectPage', attributes: {
            objectApiName: this.createType, actionName: 'new'
        }});
    }
    formatError(e) { return e?.body?.message || e?.message || 'Unable to complete the request.'; }
    async load() {
        this.busy = true; this.error = '';
        try {
            const keys = await allowedOperations();
            this.options = (keys || []).map(value => ({ value, label: ACTIONS[value] || value }));
            if (this.options.length) this.rows = await recent();
        } catch (e) { this.error = this.formatError(e); }
        finally { this.busy = false; }
    }
    async submit() {
        this.error = '';
        const raw = String(this.inputTarget || '').trim();
        const ids = raw.match(/(?:^|\/)([a-zA-Z0-9]{15}(?:[a-zA-Z0-9]{3})?)(?=$|[/?#])/);
        if (!ids) { this.error = 'Enter a Salesforce record ID or a record URL.'; return; }
        if (this.needsReason && !String(this.reason || '').trim()) { this.error = 'Provide the review reason.'; return; }
        if (this.isWriteoff && !(Number(this.reviewedAmount) > 0)) { this.error = 'Enter the approved principal amount independently verified from approval evidence.'; return; }
        this.busy = true;
        try {
            await enqueue({
                operation: this.operation, targetId: ids[1], reason: this.reason || null,
                reviewedAmount: this.isWriteoff ? Number(this.reviewedAmount) : null
            });
            this.dispatchEvent(new ShowToastEvent({ title: 'Request queued', message: 'Processing occurs when the authorized worker runs. Check the status below.', variant: 'success' }));
            this.rows = await recent();
            this.reason = ''; this.reviewedAmount = null;
        } catch (e) { this.error = this.formatError(e); }
        finally { this.busy = false; }
    }
}
