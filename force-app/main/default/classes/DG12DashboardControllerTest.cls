@IsTest private class DG12DashboardControllerTest {
    @IsTest static void demoKpis(){
        DG7Seed.run();Test.startTest();Map<String,Object> d=DG12DashboardController.loadDashboard();Test.stopTest();
        System.assertEquals(4,d.get('invoiceCount'));System.assertEquals(Decimal.valueOf('56000'),d.get('principal'));
        System.assertEquals(4,d.get('overdueCount'));System.assertEquals(2,((List<Account>)d.get('buyers')).size());
    }
    @IsTest static void emptyKpis(){
        Map<String,Object> d=DG12DashboardController.loadDashboard();System.assertEquals(0,d.get('invoiceCount'));System.assertEquals(0,((List<Account>)d.get('buyers')).size());
    }
}
