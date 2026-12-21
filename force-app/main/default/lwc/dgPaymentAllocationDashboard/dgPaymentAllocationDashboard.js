import { LightningElement, api, wire } from 'lwc';
import { getRecord, getRecords } from 'lightning/uiRecordApi';
import { getRelatedListRecords } from 'lightning/uiRelatedListApi';

const RELATIONSHIP_ID = 'Payment_Allocations__r';
const PAGE_SIZE = 500;
const PAYMENT_REQUIRED = ['payment__c.Name'];
const PAYMENT_OPTIONAL = [
    'Buyer__c', 'Payment_Reference_Number__c', 'Payment_Date__c',
    'Payment_Status__c', 'Allocation_Status__c', 'Payment_Amount__c',
    'Principal_Allocated_Amount__c', 'Interest_Allocated_Amount__c',
    'Total_Allocated_Amount__c', 'Unallocated_Amount__c'
].map(f => 'payment__c.' + f);
const ALLOCATION_REQUIRED = ['Payment_Allocation__c.Name', 'Payment_Allocation__c.payment__c'];
const ALLOCATION_OPTIONAL = [
    'invoice__c', 'Allocation_Sequence__c', 'Allocation_Status__c',
    'Principal_Allocated_Amount__c', 'Interest_Allocated_Amount__c',
    'Total_Allocated_Amount__c', 'Allocation_Date__c', 'Reversal_Date__c'
].map(f => 'Payment_Allocation__c.' + f);

const COLUMNS = [
    { label: 'Allocation', fieldName: 'allocationUrl', type: 'url',
        typeAttributes: { label: { fieldName: 'name' }, target: '_self' }, initialWidth: 150 },
    { label: 'Invoice', fieldName: 'invoiceUrl', type: 'url',
        typeAttributes: { label: { fieldName: 'invoiceLabel' }, target: '_self' }, initialWidth: 235 },
    { label: 'FIFO order', fieldName: 'sequence', type: 'number', initialWidth: 105 },
    { label: 'Principal', fieldName: 'principal', initialWidth: 125 },
    { label: 'Interest', fieldName: 'interest', initialWidth: 115 },
    { label: 'Total', fieldName: 'total', initialWidth: 125 },
    { label: 'Status', fieldName: 'status', initialWidth: 125 },
    { label: 'Allocation date', fieldName: 'allocationDate', initialWidth: 135 },
    { label: 'Reversal date', fieldName: 'reversalDate', initialWidth: 135 }
];

function field(record, apiName) {
    return record && record.fields ? record.fields[apiName] : undefined;
}
function raw(record, apiName) {
    const f = field(record, apiName);
    return f ? f.value : undefined;
}
function display(record, apiName) {
    const f = field(record, apiName);
    if (!f || f.value === null || f.value === undefined || f.value === '') return '—';
    if (f.displayValue !== null && f.displayValue !== undefined && f.displayValue !== '') return String(f.displayValue);
    if (typeof f.value === 'number') return f.value.toLocaleString(undefined, {maximumFractionDigits: 2});
    if (typeof f.value === 'object') return '—';
    return String(f.value);
}
function sameId(a, b) {
    return typeof a === 'string' && typeof b === 'string' && a.slice(0, 15) === b.slice(0, 15);
}
function lookupId(record, apiName) {
    const v = raw(record, apiName);
    return typeof v === 'string' ? v : (v && v.id);
}
function url(objectName, id) {
    return id && /^[a-zA-Z0-9]{15,18}$/.test(id) ? '/lightning/r/' + objectName + '/' + id + '/view' : null;
}
function lookupLabel(record, apiName, fallback) {
    const f = field(record, apiName);
    return f && f.displayValue ? String(f.displayValue) : fallback;
}
function errorText(error) {
    if (!error) return '';
    if (Array.isArray(error.body)) return error.body.map(x => x.message).join('; ');
    return (error.body && error.body.message) || error.message || 'Data could not be loaded.';
}

export default class DgPaymentAllocationDashboard extends LightningElement {
    @api recordId;
    columns = COLUMNS;
    filter = 'all';
    filterOptions = [
        { label: 'All allocations', value: 'all' },
        { label: 'Reversed only', value: 'reversed' },
        { label: 'Active only', value: 'active' }
    ];

    @wire(getRecord, { recordId: '$recordId', fields: PAYMENT_REQUIRED, optionalFields: PAYMENT_OPTIONAL })
    payment;

    @wire(getRelatedListRecords, {
        parentRecordId: '$recordId',
        relatedListId: RELATIONSHIP_ID,
        fields: ALLOCATION_REQUIRED,
        optionalFields: ALLOCATION_OPTIONAL,
        pageSize: PAGE_SIZE
    })
    receiveLedger(result) {
        this.ledger = result;
        const records = result.data && Array.isArray(result.data.records) ? result.data.records : [];
        const ids = [...new Set(records
            .filter(r => sameId(lookupId(r, 'payment__c'), this.recordId))
            .map(r => lookupId(r, 'invoice__c')).filter(Boolean))];
        this.invoiceQueries = ids.length ? [{
            recordIds: ids, fields: ['Invoice__c.Name'],
            optionalFields: ['Invoice__c.Invoice_Reference_Number__c']
        }] : undefined;
    }

    ledger;
    invoiceQueries;
    @wire(getRecords, { records: '$invoiceQueries' })
    invoiceResults;

    get invoiceNames() {
        const names = new Map();
        const data = this.invoiceResults && this.invoiceResults.data;
        for (const entry of (data && data.results) || []) {
            if (entry.statusCode === 200 && entry.result && entry.result.id) {
                const name = display(entry.result, 'Name');
                const reference = display(entry.result, 'Invoice_Reference_Number__c');
                names.set(entry.result.id.slice(0, 15), reference === '—' ? name : name + ' · ' + reference);
            }
        }
        return names;
    }

    get currentPayment() {
        const data = this.payment && this.payment.data;
        return data && sameId(data.id, this.recordId) ? data : undefined;
    }
    get paymentError() { return errorText(this.payment && this.payment.error); }
    get paymentLoading() { return !this.currentPayment && !this.paymentError; }
    get ledgerError() { return errorText(this.ledger && this.ledger.error); }
    get ledgerLoading() { return !this.ledgerError && !(this.ledger && this.ledger.data); }
    get name() { return display(this.currentPayment, 'Name'); }
    get reference() { return display(this.currentPayment, 'Payment_Reference_Number__c'); }
    get paymentDate() { return display(this.currentPayment, 'Payment_Date__c'); }
    get paymentStatus() { return display(this.currentPayment, 'Payment_Status__c'); }
    get allocationStatus() { return display(this.currentPayment, 'Allocation_Status__c'); }
    get buyerUrl() { return url('Account', lookupId(this.currentPayment, 'Buyer__c')); }
    get buyerLabel() { return lookupLabel(this.currentPayment, 'Buyer__c', 'View buyer'); }

    get cards() {
        return [
            { label: 'Payment received', api: 'Payment_Amount__c', style: 'metric received' },
            { label: 'Principal allocated', api: 'Principal_Allocated_Amount__c', style: 'metric' },
            { label: 'Interest allocated', api: 'Interest_Allocated_Amount__c', style: 'metric' },
            { label: 'Total allocated', api: 'Total_Allocated_Amount__c', style: 'metric allocated' },
            { label: 'Unallocated balance', api: 'Unallocated_Amount__c', style: 'metric remaining' }
        ].map(c => ({ ...c, value: display(this.currentPayment, c.api) }));
    }
    get received() { return raw(this.currentPayment, 'Payment_Amount__c'); }
    get allocated() { return raw(this.currentPayment, 'Total_Allocated_Amount__c'); }
    get hasProgress() {
        return typeof this.received === 'number' && this.received > 0 &&
            typeof this.allocated === 'number' && Number.isFinite(this.allocated) &&
            this.allocated >= 0 && this.allocated <= this.received;
    }
    get percentage() { return this.hasProgress ? Math.round(this.allocated / this.received * 1000) / 10 : 0; }
    get percentageLabel() { return this.percentage + '% allocated'; }
    get barStyle() { return 'width: ' + this.percentage + '%;'; }
    get records() {
        const data = this.ledger && this.ledger.data;
        return data && Array.isArray(data.records) ? data.records : [];
    }
    get rows() {
        // Defense in depth: even while navigating between payments, never render a different parent's ledger.
        const names = this.invoiceNames;
        return this.records.filter(r => sameId(lookupId(r, 'payment__c'), this.recordId)).map(r => {
            const statusValue = raw(r, 'Allocation_Status__c');
            const invoiceId = lookupId(r, 'invoice__c');
            const invoiceLabel = (invoiceId && names.get(invoiceId.slice(0, 15))) || lookupLabel(r, 'invoice__c', invoiceId ? 'Invoice ' + invoiceId.slice(-6) : '—');
            const seq = raw(r, 'Allocation_Sequence__c');
            return {
                id: r.id, name: display(r, 'Name'), allocationUrl: url('Payment_Allocation__c', r.id),
                invoiceLabel, invoiceUrl: url('Invoice__c', invoiceId),
                sequence: typeof seq === 'number' ? seq : null,
                principal: display(r, 'Principal_Allocated_Amount__c'),
                interest: display(r, 'Interest_Allocated_Amount__c'),
                total: display(r, 'Total_Allocated_Amount__c'),
                status: display(r, 'Allocation_Status__c'),
                active: typeof statusValue === 'string' && statusValue.toLowerCase() === 'active',
                reversed: typeof statusValue === 'string' && statusValue.toLowerCase() === 'reversed',
                allocationDate: display(r, 'Allocation_Date__c'),
                reversalDate: display(r, 'Reversal_Date__c')
            };
        }).sort((a, b) => (a.sequence ?? Number.MAX_SAFE_INTEGER) - (b.sequence ?? Number.MAX_SAFE_INTEGER) || a.name.localeCompare(b.name));
    }
    get filteredRows() {
        if (this.filter === 'reversed') return this.rows.filter(r => r.reversed);
        if (this.filter === 'active') return this.rows.filter(r => r.active);
        return this.rows;
    }
    get hasRows() { return this.filteredRows.length > 0; }
    get rowCountLabel() { return this.filteredRows.length + ' of ' + this.rows.length + ' loaded allocations'; }
    get listMayBeLimited() {
        const data = this.ledger && this.ledger.data;
        return !!(data && (data.nextPageToken || this.records.length >= PAGE_SIZE));
    }
    get lookupMismatch() { return this.records.length !== this.rows.length; }
    handleFilter(event) { this.filter = event.detail.value; }
}
