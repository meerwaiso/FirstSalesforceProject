/**
 * [SCRUM-562] SCRUM562DiscountGateTest — 509-Integration (Design ADR-6,
 * Technischer Abnahme-Check 5): Rabatt über dem vereinbarten Level
 * → Discount_Request__c Auto-Anlage, Close-Won-Block bis Entscheidung,
 * Entscheidung mit Begründung, Gate-Meldung nennt Level + Gap.
 *
 * Haus-Pattern SCRUM509DiscountApprovalTest vollstaendig übernommen:
 * REP_PS/APPROVER_PS-Bundles + ops1-Config-Fixture (mkConfig/mkBand),
 * mapRep OUTSIDE runAs (Runner-CMOM-Zugriff gemessen 509), decide() in
 * runAs(mgr), onlyRequest()-Lesezugriff in runAs(ops1).
 */
@isTest
private class SCRUM562DiscountGateTest {

    private static final String[] REP_PS = new String[] {
        'SCRUM562_Rahmenvertraege_Sales',
        // Haus-467: Opportunity-Saves/Updates laufen über die orgweite
        // AfterUpdate-Kette (FollowupMonitoringHandler, USER-Mode-FLS).
        'SCRUM467_TestObjectAccess',
        // Haus-459: die Kette liest Followup_Obligation__c-Felder — 467/520
        // geben dort KEINE Feldrechte (Laufzeit-Befund 707WU00001cdsfJ).
        'SCRUM459_FollowupMonitoring_Read',
        'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM509_DiscountApproval_Rep',
        'SCRUM445_DirectManager_Read', 'SCRUM445_Discount_System',
        'SCRUM509_DiscountApproval_Write'
    };
    private static final String[] APPROVER_PS = new String[] {
        'SCRUM562_Rahmenvertraege_Sales',
        'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM509_DiscountApproval_Approver',
        'SCRUM445_DirectManager_Read', 'SCRUM445_Discount_System',
        'SCRUM509_DiscountApproval_Write'
    };

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String[] roles = new String[] { 'rep', 'mgr', 'ops' };
        List<User> users = new List<User>();
        for (String role : roles) {
            String uname = 'scr562_gate' + role + '@scr562.example.invalid';
            users.add(new User(ProfileId = p.Id, LastName = 'SCRUM562GateFixture',
                Alias = 's562g' + role.substring(0, 1) + role.substring(1, 3),
                Email = uname, Username = uname, EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
                TimeZoneSidKey = 'Europe/Berlin'));
        }
        insert users;
        Map<String, Id> roleIds = new Map<String, Id>();
        for (User u : [SELECT Id, Username FROM User
                       WHERE Username LIKE 'scr562_gate%']) {
            roleIds.put(u.Username.substringBetween('scr562_gate', '@'), u.Id);
        }
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet]) {
            psIds.put(ps.Name, ps.Id);
        }
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (String role : roleIds.keySet()) {
            String[] names = (role == 'mgr') ? APPROVER_PS
                : (role == 'ops')
                    ? new String[] { 'SCRUM509_DiscountApproval_SalesOps',
                                     'SCRUM509_DiscountApproval_Write',
                                     'SCRUM445_Discount_Read', 'SCRUM445_Discount_System',
                                     'SCRUM445_DirectManager_Read' }
                    : REP_PS;
            for (String n : names) {
                Id pid = psIds.get(n);
                System.assert(pid != null, 'precondition: PS ' + n + ' deployed');
                psa.add(new PermissionSetAssignment(AssigneeId = roleIds.get(role),
                                                    PermissionSetId = pid));
            }
        }
        insert psa;
    }

    private static User fixtureUser(String role) {
        return [SELECT Id FROM User
                WHERE Username = :('scr562_gate' + role + '@scr562.example.invalid') LIMIT 1];
    }

    /** Config + Basis-Band (No_Approval 15 — die Band-Schwelle bleibt HOH,
     *  damit bei 10 % NUR das Vertragsgate zugreift). House-509-Muster. */
    private static Id mkConfig() {
        Id cfgId;
        System.runAs(fixtureUser('ops')) {
            Discount_Approval_Config__c c = new Discount_Approval_Config__c(
                Reminder_Working_Days__c = 2, Escalation_Grace_Working_Days__c = 2,
                Reapproval_Amount_Change_Pct__c = 10);
            insert c;
            cfgId = c.Id;
            insert new Discount_Policy_Band__c(Config__c = c.Id, Band_Min_Amount__c = 0,
                No_Approval_Upto_Pct__c = 15, Manager_Upto_Pct__c = 15,
                Requires_HeadOfSales_Above__c = false);
        }
        return cfgId;
    }

    /** Vertrag mit Stufe 1 (0 EUR / 3 %) + Recalc, damit Gueltiger_Rabatt 3 % ist.
     *  3 % (nicht 5 %) ist absichtlich gewaehlt: die ORG-Config hat gemessen
     *  No_Approval_Upto=5 — ein Deal mit 5 % liegt ueber dem VertragLevel (3 %)
     *  ABER innerhalb der Band-Schwelle, damit NUR das Vertragsgate zugreift
     *  (Isolation, Laufzeit-Befund 707WU00001ce4I0). */
    private static Id mkContractWithLevel(Id kunde) {
        Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = kunde,
            Start_Datum__c = Date.today().addDays(-10),
            Ende_Datum__c = Date.today().addDays(355),
            Zugesagtes_Volumen_EUR__c = 200000);
        insert v;
        insert new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 1,
                                          Schwelle_EUR__c = 0, Rabatt_Prozent__c = 3);
        return v.Id;
    }

    private static Discount_Request__c onlyRequest(Id oppId) {
        List<Discount_Request__c> rs;
        System.runAs(fixtureUser('ops')) {
            rs = [SELECT Id, Status__c, Current_Level__c, Current_Approver__c,
                         Requested_Discount_Pct__c
                  FROM Discount_Request__c
                  WHERE Opportunity__c = :oppId ORDER BY CreatedDate DESC];
        }
        return rs.isEmpty() ? null : rs[0];
    }

    // ---------- 5: Auto-Anlage + Close-Won-Block + Entscheidung ----------
    @isTest
    static void contractGateAutoCreatesRequestAndBlocksWonUntilDecision() {
        User rep = fixtureUser('rep');
        User mgr = fixtureUser('mgr');
        mkConfig();
        insert new DiscountApprovalManager__c(Rep__c = rep.Id, Manager__c = mgr.Id); // Runner-Kontext (Haus 509)

        Id accountId = null; Id oppId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Gate');
            insert a;
            accountId = a.Id;
            mkContractWithLevel(accountId);
        }
        // Recalc VOR dem Deal-Insert: Gueltiger_Rabatt = 3 % (Stufe 1). Ohne
        // ihn ist agreed null (0) und das Gate feuerte aus dem falschen Grund.
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Opportunity o = new Opportunity(Name = 'V562 gate-deal', AccountId = accountId,
                                            StageName = 'Prospecting',
                                            CloseDate = Date.today().addMonths(2),
                                            Amount = 100000, Discount_in_Pct__c = 5);
            insert o;
            oppId = o.Id;
        }

        // Auto-Anlage: 5 % > Level 3 % → Antrag. Die ORG-Band-Schwelle liegt
        // bei 5 % (gemessen) — 5 % ist dort NICHT zustimmungspflichtig, das
        // Vertragsgate ist die einzige Quelle → isolierter Nachweis.
        Discount_Request__c req = onlyRequest(oppId);
        System.assertNotEquals(null, req,
            'AC5: a discount above the agreed level auto-creates a request.');
        System.assertEquals('Pending', req.Status__c, 'AC5: pending at submission.');
        System.assertEquals(5, req.Requested_Discount_Pct__c, 'AC5: requested discount snapshotted.');
        System.assertEquals(mgr.Id, req.Current_Approver__c,
            'AC5: the mapped manager is the approver (509 lifecycle unchanged).');

        // Close-Won-Block bis Entscheidung
        DmlException blocked = null;
        System.runAs(rep) {
            try {
                update new Opportunity(Id = oppId, StageName = 'Closed Won');
            } catch (DmlException e) { blocked = e; }
        }
        System.assert(blocked != null, 'AC5: closing as Won above the agreed level is refused.');

        // Gate-Meldung nennt agreed level + Gap (ADR-6, direkt auf der
        // Service-Schicht — der Trigger-Pfad ist per onlyRequest deckend).
        Opportunity gateOpp = [SELECT Id, AccountId, Discount_in_Pct__c
                               FROM Opportunity WHERE Id = :oppId];
        String gateHint = DiscountApprovalService.contractGateHint(gateOpp);
        System.assert(gateHint.contains('Framework agreement'),
            'AC5: the hint names the framework agreement, got: ' + gateHint);
        System.assert(gateHint.contains('agreed level 1 at 3'),
            'AC5: the hint names the agreed level + discount, got: ' + gateHint);
        System.assert(gateHint.contains('gap to the next level'),
            'AC5: the hint names the gap to the next level, got: ' + gateHint);

        // Entscheidung mit Begründung (509-Controller) → Won geht
        System.runAs(mgr) {
            DiscountApprovalController.decide(req.Id, true, 'Kundenfrage, Stufe-Überschreitung');
        }
        System.runAs(rep) {
            update new Opportunity(Id = oppId, StageName = 'Closed Won');
        }
        Opportunity won = [SELECT StageName FROM Opportunity WHERE Id = :oppId];
        System.assertEquals('Closed Won', String.valueOf(won.StageName),
            'AC5: after the manager decision the won close passes.');
    }

    // ---------- Rabatt auf/unter dem Level: kein Vertragsgate ----------
    @isTest
    static void discountAtOrBelowLevelDoesNotGate() {
        User rep = fixtureUser('rep');
        mkConfig();
        Id accountId = null; Id oppAt = null; Id oppBelow = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Gate Below');
            insert a;
            accountId = a.Id;
            mkContractWithLevel(accountId);
        }
        // Recalc VOR den Deal-Inserts: ohne ihn ist Gueltiger_Rabatt noch
        // null (agreed=0) und JEDER Deal mit Rabatt wuerde das Gate feuern
        // (Laufzeit-Befund 707WU00001ce4I0).
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            // 3 % == Level 3 %: weder Vertragsgate noch Band (ORG No_Approval
            // = 5, gemessen) greift — auch nicht auf dem Direct-Won-Pfad.
            Opportunity at = new Opportunity(Name = 'V562 gate-at', AccountId = accountId,
                                             StageName = 'Closed Won',
                                             CloseDate = Date.today(),
                                             Amount = 50000, Discount_in_Pct__c = 3);
            insert at;
            oppAt = at.Id;
            Opportunity below = new Opportunity(Name = 'V562 gate-below', AccountId = accountId,
                                                StageName = 'Prospecting',
                                                CloseDate = Date.today().addMonths(2),
                                                Amount = 50000, Discount_in_Pct__c = 2);
            insert below;
            oppBelow = below.Id;
        }
        System.assertEquals(null, onlyRequest(oppAt),
            'AC5: a discount exactly at the agreed level needs no framework approval.');
        System.assertEquals(null, onlyRequest(oppBelow),
            'AC5: a discount below the agreed level needs no framework approval.');
        // Und: Close Won geht ohne Block
        System.runAs(rep) {
            update new Opportunity(Id = oppBelow, StageName = 'Closed Won');
        }
    }

    // ---------- ADR-6 Config-Fallback: Gate-Funktionen sind config-unabhängig ----------
    @isTest
    static void contractGateFunctionsWorkWithoutConfigDependency() {
        // Die Handler-Zweige bei getConfig()==null wrappen exakt diese
        // Funktionen (addError mit Vertragshinweis); sie selbst lesen keine
        // Config. Direkter Nachweis der Kernzeilen (Haus-Präzedenz 509
        // ac4_configSingletonCore: Trigger-Pfade hinter Test.isRunningTest
        // werden direkt auf der Service-Schicht getestet).
        User rep = fixtureUser('rep');
        Id accountId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Gate Fn');
            insert a;
            accountId = a.Id;
            mkContractWithLevel(accountId);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        Opportunity above = new Opportunity(Name = 'fn-above', AccountId = accountId,
                                            StageName = 'Prospecting',
                                            CloseDate = Date.today().addMonths(2),
                                            Discount_in_Pct__c = 10);
        Opportunity atLevel = new Opportunity(Name = 'fn-at', AccountId = accountId,
                                              StageName = 'Prospecting',
                                              CloseDate = Date.today().addMonths(2),
                                              Discount_in_Pct__c = 3);
        Opportunity noDiscount = new Opportunity(Name = 'fn-none', AccountId = accountId,
                                                 StageName = 'Prospecting',
                                                 CloseDate = Date.today().addMonths(2));
        Opportunity foreignAccount = new Opportunity(Name = 'fn-foreign', AccountId = null,
                                                     StageName = 'Prospecting',
                                                     CloseDate = Date.today().addMonths(2),
                                                     Discount_in_Pct__c = 99);
        System.assertEquals(true, DiscountApprovalService.contractGateAboveLevel(above),
            'ADR-6: 10 % > agreed 3 % → gate.');
        System.assertEquals(false, DiscountApprovalService.contractGateAboveLevel(atLevel),
            'ADR-6: 3 % == agreed 3 % → no gate.');
        System.assertEquals(false, DiscountApprovalService.contractGateAboveLevel(noDiscount),
            'ADR-6: no discount → no gate.');
        System.assertEquals(false, DiscountApprovalService.contractGateAboveLevel(foreignAccount),
            'ADR-6: no account → no gate.');
        System.assertEquals(null, DiscountApprovalService.contractGate(foreignAccount),
            'ADR-6: contractGate null without account.');
    }
}
