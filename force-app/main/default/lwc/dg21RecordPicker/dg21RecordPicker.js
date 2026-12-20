import { LightningElement, api } from 'lwc';
import { FlowAttributeChangeEvent } from 'lightning/flowSupport';
export default class Dg21RecordPicker extends LightningElement {
    @api label = 'Select record';
    @api objectApiName;
    _record = null;
    @api get selectedRecordId() { return this._record; }
    set selectedRecordId(v) { this._record = v; }
    handleChange(e) {
        this._record = e.detail.recordId;
        this.dispatchEvent(new FlowAttributeChangeEvent('selectedRecordId', this._record));
    }
    @api validate() {
        return this._record ? {isValid:true} : {isValid:false,errorMessage:'Select a record before continuing.'};
    }
}
