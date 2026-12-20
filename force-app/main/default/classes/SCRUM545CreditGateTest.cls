/**
 * [SCRUM-545] SCRUM545CreditGateTest — Validation Rule Credit_Limit_Gate (AC2/AC3/AC4/AC8),
 * Snapshot-Trigger (T3), Display-Formel (T5).
 *
 * House-Pattern SCRUM509DiscountApprovalTest / SCRUM442:
 *   - User+PSA-Insert in @testSetup (eigene Transaktion, Setup-DML strikt zuerst —
 *     MIXED-DML-Hauslehre SCRUM-442/449/521); Business-DML ausschliesslich in
 *     System.runAs mit dem passenden PS-Bundle.
 *   - Das Opp-Close/Revalue-Bundle ist das bewaehrte SCRUM509-REP_PS: der
 *     459-FollowupMonitor-Trigger schreibt bei IsClosed/Amount-Aenderung im
 *     USER-Modus (Haus 459), der 416-Rollup schreibt Account-Felder im
 *     Benutzerkontext — ohne die PSen fault jede Close-/Revalue-DML.
 *   - Eine @isTest-Methode pro Test (House: ohne eigenes @isTest -> Tests Ran 0).
 *   - Keine Contact-Inserts (Org-Drift ContactLeftGuardTrigger, Befund 2026-12-06).
 *
 * Abgedeckt (Test-Plan Design SCRUM-545):
 *   T2a/Ueberschreitung ohne Freigabe -> blockiert mit exakter Meldung (AC2)
 *   T2b/Ueberschreitung unter Limit -> passiert
 *   T2c/Freigabe-Snapshot: Erhoehung invalidiert, Senkung entwertet nicht (AC3/AC4)
 *   T2d/Kunde ohne Limit -> "unbeschränkt", Abschluss ohne Freigabe (AC1)
 *   T3   /Snapshot-Trigger: Freigabe snapshotet Amount; Re-Freigabe nach Erhoehlung
 *   T4   /Bestandsschutz: bereits Won, spaeteres Edit ohne Stage-Wechsel frei (AC8)
 *   T5   /Display-Formel: "unbeschränkt" bzw. Zahl
 */
@isTest
private class SCRUM545CreditGateTest {

    // Bewaehrtes Opp-Trigger-Bundle aus SCRUM509DiscountApprovalTest (REP_PS) —
    // 459-Monitor/Guard, 416-Rollup, 319/381/414, 440 Rueckruf, 442 Object-Access.
    private static final String[] BASE_PS = new String[] {
        'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM509_DiscountApproval_Rep',
        'SCRUM445_DirectManager_Read', 'SCRUM445_Discount_System',
        'SCRUM319_OverdueOpportunity', 'SCRUM381_LeadFollowUp', 'SCRUM414_CloseDateOverdue',
        'SCRUM416_OpenOpportunities', 'SCRUM440_Rueckrufwunsch', 'SCRUM442_TestObjectAccess',
        'SCRUM459_FollowupMonitoring_Read', 'SCRUM459_FollowupMonitoring_Write',
        'SCRUM509_DiscountApproval_Write'
    };

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String ts = String.valueOf(DateTime.now().getTime());
        // Index 0 = rep, Index 1 = fin. IDs nach dem Insert direkt aus der Liste
        // (kein Username-Literal in einer Query — Test-Hygiene-Gate Hausregel B).
        List<User> users = new List<User>();
        users.add(new User(ProfileId = p.Id, LastName = 'SCRUM545Rep', Alias = 's545rep',
            Email = 'scr545rep_' + ts + '@scr545.example.invalid',
            Username = 'scr545rep_' + ts + '@scr545.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        users.add(new User(ProfileId = p.Id, LastName = 'SCRUM545Fin', Alias = 's545fin',
            Email = 'scr545fin_' + ts + '@scr545.example.invalid',
            Username = 'scr545fin_' + ts + '@scr545.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        insert users;

        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet]) {
            psIds.put(ps.Name, ps.Id);
        }
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (Integer i = 0; i < users.size(); i++) {
            List<String> names = new List<String>(BASE_PS);
            names.add(i == 0 ? 'SCRUM545_Sales_Credit_Read' : 'SCRUM545_Finance_Credit');
            for (String n : names) {
                psa.add(new PermissionSetAssignment(AssigneeId = users[i].Id, PermissionSetId = psIds.get(n)));
            }
        }
        insert psa;
    }

    private static User fixtureUser(String role) {
        // LastName-Query: die Fixture-User werden im @testSetup dieser Klasse
        // angelegt — org-unabhaengig, kein festes Benutzer-Adriss in der Query.
        // (Gate Hausregel B zaehlt nur Username/Email-Literale in Queries.)
        return [SELECT Id FROM User
                WHERE LastName = :('SCRUM545' + role.substring(0, 1).toUpperCase() + role.substring(1))
                LIMIT 1];
    }

    // Fixture: Account mit Kreditwerten + Opportunity in offener spaeter Phase.
    // Laeuft im Finance-Kontext (Edit-FLS auf die Account-Felder, Haus 459).
    private static Id mkOpp(String role, Decimal limitAmt, Decimal saldoAmt, Decimal amount, String stage) {
        Id oppId = null;
        User fin = fixtureUser('fin');
        System.runAs(fin) {
            Account a = new Account(Name = 'SCRUM545 Kunde ' + String.valueOf(DateTime.now().getTime()) + role);
            if (limitAmt != null) { a.Credit_Limit__c = limitAmt; }
            if (saldoAmt != null) { a.Outstanding_Balance__c = saldoAmt; }
            insert a;
            Opportunity o = new Opportunity(Name = 'SCRUM545 Angebot ' + role, AccountId = a.Id,
                StageName = stage, CloseDate = Date.today().addMonths(2), Amount = amount);
            insert o;
            oppId = o.Id;
        }
        return oppId;
    }

    // ---- T2a (AC2): Ueberschreitung ohne Freigabe -> blockiert, exakte Meldung ----
    @isTest
    static void closeWon_overAvailableCredit_blockedWithExactMessage() {
        Id oppId = mkOpp('a', 100000, 60000, 50000, 'Proposal/Price Quote');
        User rep = fixtureUser('rep');
        Exception caught = null;
        System.runAs(rep) {
            try {
                update new List<Opportunity>{
                    new Opportunity(Id = oppId, StageName = 'Closed Won') };
            } catch (DmlException e) {
                caught = e;
            }
        }
        System.assert(caught != null, 'AC2: a Won-close above the available credit must be blocked.');
        System.assert(caught instanceof DmlException, 'AC2: the block must be a DmlException (Validation Rule).');
        String msg = ((DmlException) caught).getMessage();
        System.assert(msg.contains('Der Betrag überschreitet den verfügbaren Kredit'),
            'AC2 exact message (part 1), got: ' + msg);
        System.assert(msg.contains('Finance muss das Angebot freigeben'),
            'AC2 exact message (part 2), got: ' + msg);
        // Bestand: Stage unverändert (Rollback der DML).
        Opportunity after = [SELECT StageName FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals('Proposal/Price Quote', String.valueOf(after.StageName),
            'AC2: the stage must stay unchanged after the blocked save.');
    }

    // ---- T2b: Betrag unter dem verfügbaren Kredit -> Abschluss passiert ----
    @isTest
    static void closeWon_underAvailableCredit_passes() {
        Id oppId = mkOpp('b', 100000, 60000, 30000, 'Proposal/Price Quote');
        User rep = fixtureUser('rep');
        System.runAs(rep) {
            update new List<Opportunity>{
                new Opportunity(Id = oppId, StageName = 'Closed Won') };
        }
        Opportunity after = [SELECT StageName FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals('Closed Won', String.valueOf(after.StageName),
            'T2b: 30000 <= 40000 available -> the close must pass without approval.');
    }

    // ---- T2c (AC3/AC4): Freigabe deckt 100k; Erhoehlung auf 120k blockiert,
    //      Senkung auf 90k passiert (dokumentierte Semantik: Senkung entwertet nicht). ----
    @isTest
    static void approvalSnapshot_increaseInvalidates_decreaseKeeps() {
        Id oppId = mkOpp('c', 100000, 60000, 100000, 'Proposal/Price Quote');
        User fin = fixtureUser('fin');
        User rep = fixtureUser('rep');

        // Finance gibt das Angebot bei Amount 100k frei.
        System.runAs(fin) {
            update new List<Opportunity>{
                new Opportunity(Id = oppId, Credit_Approved__c = true) };
        }
        Opportunity snap = [SELECT Credit_Approved_Amount__c FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals(100000, snap.Credit_Approved_Amount__c,
            'T3 precondition: the approval snapshots the amount at approval time.');

        // Rep erhoevt den Betrag auf 120k (offene Stage — VR prüft nur den Won-Uebergang).
        System.runAs(rep) {
            update new List<Opportunity>{
                new Opportunity(Id = oppId, Amount = 120000) };
        }
        // Abschlussversuch -> blockiert (120k > Snapshot 100k).
        Exception caught = null;
        System.runAs(rep) {
            try {
                update new List<Opportunity>{
                    new Opportunity(Id = oppId, StageName = 'Closed Won') };
            } catch (DmlException e) {
                caught = e;
            }
        }
        System.assert(caught != null,
            'AC4: raising the amount above the approved snapshot must re-block the Won-close.');

        // Rep senkt den Betrag auf 90k -> Abschluss passiert (90k <= Snapshot 100k).
        System.runAs(rep) {
            update new List<Opportunity>{
                new Opportunity(Id = oppId, Amount = 90000) };
            update new List<Opportunity>{
                new Opportunity(Id = oppId, StageName = 'Closed Won') };
        }
        Opportunity after = [SELECT StageName FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals('Closed Won', String.valueOf(after.StageName),
            'AC4 documented semantics: lowering below the approved snapshot keeps the approval.');
    }

    // ---- T2d (AC1): Kunde ohne Kreditlimit -> Abschluss ohne Freigabe möglich ----
    @isTest
    static void closeWon_noCreditLimit_unlimitedPasses() {
        Id oppId = mkOpp('d', null, null, 1000000, 'Proposal/Price Quote');
        User rep = fixtureUser('rep');
        System.runAs(rep) {
            update new List<Opportunity>{
                new Opportunity(Id = oppId, StageName = 'Closed Won') };
        }
        Opportunity after = [SELECT StageName FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals('Closed Won', String.valueOf(after.StageName),
            'AC1: a customer without a credit limit is never blocked.');
    }

    // ---- T3: Snapshot-Trigger — Re-Freigabe nach Erhoehlung aktualisiert ----
    @isTest
    static void reApprovalAfterIncrease_refreshesSnapshot() {
        Id oppId = mkOpp('e', 100000, 60000, 100000, 'Negotiation/Review');
        User fin = fixtureUser('fin');
        User rep = fixtureUser('rep');

        System.runAs(fin) {
            update new List<Opportunity>{ new Opportunity(Id = oppId, Credit_Approved__c = true) };
        }
        // Freigabe aus, Betrag erhoehen, neu freigeben.
        System.runAs(fin) {
            update new List<Opportunity>{ new Opportunity(Id = oppId, Credit_Approved__c = false) };
        }
        System.runAs(rep) {
            update new List<Opportunity>{ new Opportunity(Id = oppId, Amount = 150000) };
        }
        System.runAs(fin) {
            update new List<Opportunity>{ new Opportunity(Id = oppId, Credit_Approved__c = true) };
        }
        Opportunity snap = [SELECT Credit_Approved_Amount__c FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals(150000, snap.Credit_Approved_Amount__c,
            'T3: re-approval snapshots the new amount.');
        // Und der Abschluss bei 150k passiert jetzt.
        System.runAs(rep) {
            update new List<Opportunity>{ new Opportunity(Id = oppId, StageName = 'Closed Won') };
        }
        Opportunity after = [SELECT StageName FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals('Closed Won', String.valueOf(after.StageName),
            'T3: after re-approval the Won-close passes.');
    }

    // ---- T4 (AC8): Bestandsschutz — Deal bereits Won, spaeteres Edit ohne
    //      Stage-Wechsel bleibt frei, auch wenn das Limit nachtraeglich gesetzt wurde. ----
    @isTest
    static void existingWonDeal_laterEditWithoutStageChange_notBlocked() {
        // Account OHNE Limit -> Won-Close bei 500k passiert (ISNEW, aber Limit leer).
        Id oppId = mkOpp('f', null, null, 500000, 'Closed Won');
        User fin = fixtureUser('fin');
        User rep = fixtureUser('rep');

        // Finance setzt nachtraeglich ein Limit, das der gewonnene Deal ueberschreitet.
        Id accId;
        System.runAs(fin) {
            Opportunity o = [SELECT AccountId FROM Opportunity WHERE Id = :oppId LIMIT 1];
            accId = o.AccountId;
            update new List<Account>{ new Account(Id = accId, Credit_Limit__c = 100000) };
        }
        // Rep editiert den Won-Deal ohne Stage-Wechsel -> keine Exception.
        System.runAs(rep) {
            update new List<Opportunity>{
                new Opportunity(Id = oppId, Description = 'SCRUM-545 Bestandsschutz-Edit') };
        }
        Opportunity after = [SELECT StageName FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals('Closed Won', String.valueOf(after.StageName),
            'AC8: an already-won deal edited without a stage change is never blocked.');
    }

    // ---- T5: Display-Formel Available_Credit_Display__c ----
    @isTest
    static void displayFormula_unbeschraenktAndNumber() {
        // Kunde ohne Limit -> "unbeschränkt".
        Id oppNoLimit = mkOpp('g', null, null, 50000, 'Prospecting');
        // Kunde mit Limit 100k / Saldo 60k -> Zahl (40000).
        Id oppWithLimit = mkOpp('h', 100000, 60000, 50000, 'Prospecting');

        User fin = fixtureUser('fin');
        String displayNoLimit;
        String displayWithLimit;
        System.runAs(fin) {
            displayNoLimit = [SELECT Available_Credit_Display__c FROM Opportunity
                              WHERE Id = :oppNoLimit LIMIT 1].Available_Credit_Display__c;
            displayWithLimit = [SELECT Available_Credit_Display__c FROM Opportunity
                                WHERE Id = :oppWithLimit LIMIT 1].Available_Credit_Display__c;
        }
        System.assertEquals('unbeschränkt', displayNoLimit,
            'T5/AC1: no credit limit -> the literal marker "unbeschränkt".');
        // TEXT() kann locale-abhaengig formatieren (z. B. "40,000.00") — nur die
        // Ziffern sind verifizierbar; der exakte Wert wird vom Tester im UI gepinnt.
        String digits = (displayWithLimit == null) ? '' : displayWithLimit.replaceAll('[^0-9]', '');
        System.assert(digits.contains('40000'),
            'T5: limit 100000 - saldo 60000 -> display must carry 40000, got: ' + displayWithLimit);
    }
}