import { LightningElement, wire } from 'lwc';
import loadDashboard from '@salesforce/apex/DG12DashboardController.loadDashboard';
import { refreshApex } from '@salesforce/apex';
const columns = [
    {label:'Buyer',fieldName:'Name'},
    {label:'Risk score',fieldName:'Buyer_Risk_Score__c',type:'number'},
    {label:'Category',fieldName:'Risk_Category__c'},
    {label:'Credit hold',fieldName:'Credit_Hold__c',type:'boolean'},
    {label:'Last calculated',fieldName:'Last_Risk_Calculated__c',type:'date'}
];
export default class DgCollectionsDashboard extends LightningElement {
    columns = columns; data; error; loading = true; wiredResult;
    @wire(loadDashboard) wiredDashboard(result) {
        this.wiredResult = result;
        if (result.data) { this.data = result.data; this.error = undefined; this.loading = false; }
        else if (result.error) { this.data = undefined; this.error = 'Unable to load data. Check your invoice, buyer, field and Apex class access.'; this.loading = false; }
    }
    get rows() { return this.data?.buyers || []; }
    get overduePercent() { const total = Number(this.data?.principal || 0); return total > 0 ? Math.max(0,Math.min(100,Math.round(100*Number(this.data?.overdue || 0)/total))) : 0; }
    async refresh() { if (!this.wiredResult) return; this.loading = true; try { await refreshApex(this.wiredResult); } catch (e) { this.data=undefined; this.error='Refresh failed. Try again or contact your administrator.'; } finally { this.loading=false; } }
}
