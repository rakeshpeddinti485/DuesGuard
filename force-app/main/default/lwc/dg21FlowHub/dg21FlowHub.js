import { LightningElement } from 'lwc';
const FLOWS=[
 {id:'DG21_Create_Buyer',title:'Register buyer',description:'Create a DuesGuard business customer.',icon:'standard:account'},
 {id:'DG21_Create_PO',title:'Create purchase order',description:'Record order, delivery and credit terms.',icon:'standard:orders'},
 {id:'DG21_Create_Invoice',title:'Create invoice',description:'Record receivable and payment terms.',icon:'standard:document'},
 {id:'DG21_Create_Payment',title:'Record payment',description:'Enter verified receipt details.',icon:'standard:payment_gateway'},
 {id:'DG21_Allocate_Payment',title:'Allocate payment',description:'Queue controlled FIFO allocation.',icon:'standard:money'},
 {id:'DG21_Create_Followup',title:'Log follow-up',description:'Capture communication and next action.',icon:'standard:task'},
 {id:'DG21_Create_Recovery',title:'Open recovery case',description:'Queue an internal overdue invoice case.',icon:'standard:case'}
];
export default class Dg21FlowHub extends LightningElement {

    get flows() {
        const returnUrl =
            window.location.pathname +
            window.location.search;

        return FLOWS.map(flow => ({
            ...flow,
            url: `/lightning/flow/${flow.id}?retURL=${encodeURIComponent(returnUrl)}`
        }));
    }

}