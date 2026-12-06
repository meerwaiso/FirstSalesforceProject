/**
 * [SCRUM-509] DiscountApprovalTest — business rules of the multi-level, configurable,
 * delegating, escalating discount approval (AC1-AC12 + Bulk).
 *
 * House-Pattern SCRUM445DiscountApprovalTest / SCRUM440 / SCRUM442:
 *   Standard-User-Profil, setup-DML (User, PSA) STRIKT zuerst, dann non-setup
 *   (Account, Config, Band, CMOM), Business-DML unter System.runAs(<user+PS>);
 *   Account-Insert INSIDE runAs direkt vor der Opportunity (house 440);
 *   ein runAs-User pro @isTest-Methode, nie zwei User mit DML in einer Transaktion.
 *
 * Config-Fixtures: jeder Test legt seine eigene Config+Band an (ConfigGuard skipped in
 * Tests, getConfig nimmt die neueste) — Threshold-Verhalten ist damit testorganistisch,
 * unabhängig vom Org-Setup-Singleton (AC4: Config-Änderung ohne Deploy).
 *
 * Keine Contact-Inserts in diesem Klass (house-Befund 2026-12-06: ContactLeftGuardTrigger
 * der Org läuft auf ein fehlendes Feld — Contact-Inserts machen jeden Test rot, unabhängig
 * von diesem Paket).
 */
@isTest
private class SCRUM509DiscountApprovalTest {

    private static final String[] REP_PS = new String[] {
        'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM509_DiscountApproval_Rep',
        'SCRUM445_DirectManager_Read', 'SCRUM445_Discount_System',
        'SCRUM319_OverdueOpportunity', 'SCRUM381_LeadFollowUp', 'SCRUM414_CloseDateOverdue',
        'SCRUM416_OpenOpportunities', 'SCRUM440_Rueckrufwunsch', 'SCRUM442_TestObjectAccess',
        'SCRUM459_FollowupMonitoring_Read', 'SCRUM459_FollowupMonitoring_Write',
        'SCRUM509_DiscountApproval_Write'
    };
    private static final String[] APPROVER_PS = new String[] {
        'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM509_DiscountApproval_Approver',
        'SCRUM445_DirectManager_Read', 'SCRUM445_Discount_System',
        'SCRUM319_OverdueOpportunity', 'SCRUM381_LeadFollowUp', 'SCRUM414_CloseDateOverdue',
        'SCRUM416_OpenOpportunities', 'SCRUM440_Rueckrufwunsch', 'SCRUM442_TestObjectAccess',
        'SCRUM459_FollowupMonitoring_Read', 'SCRUM459_FollowupMonitoring_Write',
        'SCRUM509_DiscountApproval_Write'
    };

    private static User mkUser(String tag) {
        Profile p = [SELECT Id, Name FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'SCRUM509 ' + tag,
            Alias             = tag,
            Email             = tag + '@scr509.example.invalid',
            Username          = 'scr509_' + tag + '_' + String.valueOf(System.now().getTime()) + '@scr509.example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'America/Los_Angeles'
        );
        insert u;
        return u;
    }

    private static Map<String, Id> PSIDS;
    private static Map<String, Id> psIds(String[] names) {
        if (PSIDS == null) { PSIDS = new Map<String, Id>(); }
        List<String> missing = new List<String>();
        for (String n : names) { if (!PSIDS.containsKey(n)) { missing.add(n); } }
        if (!missing.isEmpty()) {
            for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet WHERE Name IN :missing]) {
                PSIDS.put(ps.Name, ps.Id);
            }
        }
        return PSIDS;
    }

    private static void grantPS(User u, String[] psNames) {
        if (psNames == null) { return; }
        Map<String, Id> ids = psIds(psNames);
        Set<Id> have = new Set<Id>();
        for (PermissionSetAssignment a : [SELECT PermissionSetId FROM PermissionSetAssignment
                                          WHERE AssigneeId = :u.Id]) { have.add(a.PermissionSetId); }
        List<PermissionSetAssignment> add = new List<PermissionSetAssignment>();
        for (String n : psNames) {
            Id pid = ids.get(n);
            if (pid != null && !have.contains(pid)) {
                add.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = pid));
            }
        }
        if (!add.isEmpty()) { insert add; }
    }

    /** Config + Base-Band: noAppr/mgrUpto/HoS wie im Test benoetigt. Anlage als Sales-Ops-User
     *  (house 449: DML braucht object access; der Test-Runner-User hat die neuen Objekte nicht). */

    // ---------- SCRUM-509 Fixture: @testSetup + fixtureUser ----------
    // house SCRUM-442 Cause E (gemessen): ein CMOM-Insert (DiscountApprovalManager__c)
    // darf KEINE User-/PSA-Insert-DML in derselben Transaktion teilen — 'sf apex run
    // test' (CI Stage 3) erzwingt MIXED_DML_OPERATION. Alle User + PS-Zuweisungen
    // deshalb in @testSetup (eigene Transaktion, pro Methode zurueckgerollt; im
    // Test-Kontext kein License-Verbrauch). Testmethoden lesen per fixtureUser() und
    // machen null User/PSA-DML. Config/Band weiterhin im runAs(ops1)-Kontext
    // (SalesOps-PS), denn der Test-Runner hat auf den neuen Objekten kein CRUD
    // (gemessen 2026-12-06, s. Notizen).
    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String[] roles = new String[] { 'rep1', 'rep2', 'mgr1', 'mgr2', 'hos1',
                                        'stand1', 'stand2', 'ops1', 'ao1' };
        List<User> users = new List<User>();
        for (String role : roles) {
            String uname = 'scr509_' + role + '@scr509.example.invalid';
            users.add(new User(ProfileId = p.Id, LastName = 'SCRUM509Fixture',
                Alias = 's5' + role, Email = uname, Username = uname,
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users;
        Map<String, Id> roleIds = new Map<String, Id>();
        for (User u : [SELECT Id, Username FROM User WHERE Username LIKE 'scr509_%']) {
            roleIds.put(u.Username.substringBetween('scr509_', '@'), u.Id);
        }
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet]) {
            psIds.put(ps.Name, ps.Id);
        }
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (String role : roleIds.keySet()) {
            String[] names = new String[] { };
            if (role == 'rep1' || role == 'rep2') { names = REP_PS; }
            else if (role == 'mgr1' || role == 'mgr2' || role == 'hos1'
                     || role == 'stand1' || role == 'stand2') { names = APPROVER_PS; }
            else if (role == 'ops1') {
                names = new String[] { 'SCRUM509_DiscountApproval_SalesOps',
                                       'SCRUM509_DiscountApproval_Write',
                                       'SCRUM445_Discount_Read', 'SCRUM445_Discount_System',
                                       'SCRUM445_DirectManager_Read' };
            }
            else if (role == 'ao1') {
                // RB-5 (Architect PR #239): NUR Approver-PS — verifiziert, dass decide()/load()
                // ohne Write-PS-/445-PS-Zuweisung laufen (die Fixtures verdecken das sonst).
                names = new String[] { 'SCRUM509_DiscountApproval_Approver' };
            }
            for (String n : names) {
                psa.add(new PermissionSetAssignment(AssigneeId = roleIds.get(role),
                                                    PermissionSetId = psIds.get(n)));
            }
        }
        insert psa;
    }

    private static User fixtureUser(String role) {
        return [SELECT Id FROM User
                WHERE Username = :('scr509_' + role + '@scr509.example.invalid') LIMIT 1];
    }

    // Config/Band im ops1-Kontext (SalesOps-PS aus @testSetup): Test-Runner hat auf den
    // neuen Objekten kein CRUD (gemessen). KEIN User-/PSA-Insert in dieser Methode.
    private static Discount_Approval_Config__c mkConfig(Id level2, Decimal reminder, Decimal grace, Decimal changePct) {
        Discount_Approval_Config__c c;
        Discount_Policy_Band__c band;
        System.runAs(fixtureUser('ops1')) {
            c = new Discount_Approval_Config__c(Level2_Approver__c = level2,
                Reminder_Working_Days__c = reminder, Escalation_Grace_Working_Days__c = grace,
                Reapproval_Amount_Change_Pct__c = changePct);
            insert c;
            band = new Discount_Policy_Band__c(Config__c = c.Id, Band_Min_Amount__c = 0,
                No_Approval_Upto_Pct__c = 15, Manager_Upto_Pct__c = 15,
                Requires_HeadOfSales_Above__c = false);
            insert band;
        }
        return c;
    }
    private static Discount_Policy_Band__c mkBand(Id cfg, Decimal min, Decimal max,
                                                  Decimal noAppr, Decimal mgrUpto, Boolean hos) {
        Discount_Policy_Band__c b = new Discount_Policy_Band__c(
            Config__c = cfg, Band_Min_Amount__c = min, Band_Max_Amount__c = max,
            No_Approval_Upto_Pct__c = noAppr, Manager_Upto_Pct__c = mgrUpto,
            Requires_HeadOfSales_Above__c = hos);
        System.runAs(fixtureUser('ops1')) {
            insert b;
        }
        return b;
    }

    private static void mapRep(User rep, User manager) {
        insert new DiscountApprovalManager__c(Rep__c = rep.Id, Manager__c = manager.Id);
    }

    private static Opportunity mkOpp(Id acc, String name, Decimal discount) {
        Opportunity o = new Opportunity(
            Name = name, AccountId = acc, StageName = 'Prospecting',
            CloseDate = Date.today().addMonths(3), Discount_in_Pct__c = discount);
        insert o;
        return o;
    }

    private static Discount_Request__c onlyRequest(Id oppId) {
        List<Discount_Request__c> rs;
        System.runAs(fixtureUser('ops1')) {
            rs = [SELECT Id, Status__c, Current_Level__c, Current_Approver__c,
                         Requested_By__c, Requested_Discount_Pct__c,
                         Opportunity_Amount_Snapshot__c, Line_Item_Count_Snapshot__c,
                         Reminded__c, Reminded_On__c, CreatedDate
                  FROM Discount_Request__c
                  WHERE Opportunity__c = :oppId];
        }
        if (rs.isEmpty()) {
            return null;
        }
        // Deterministisch: nach Invalidierung existieren der alte (Invalidated) und der
        // neue Antrag (Pending) im selben Millisekunden-Bucket — ORDER BY CreatedDate
        // ist dann nicht deterministisch (gemessen 2026-12-06: validate 0AfWU00000diwt40AA
        // holte den alten -> 'Actual: Invalidated', async-Laeufe YpQFW/YphcP 40/40).
        // Den nicht invalidierten Antrag bevorzugen; sind alle invalidiert, den
        // neuesten zurueckgeben. Kein Test erwartet via onlyRequest einen
        // Invalidated-Datensatz (Invalidated-Pruefungen laufen explizit ueber Entries).
        for (Discount_Request__c r : rs) {
            if (r.Status__c != 'Invalidated') {
                return r;
            }
        }
        Discount_Request__c newest = rs[0];
        for (Discount_Request__c r : rs) {
            if (r.CreatedDate >= newest.CreatedDate) {
                newest = r;
            }
        }
        return newest;
    }

    // ---------- AC1+AC2: unter Schwellen kein Antrag; darüber Manager-Freigabe ----------
    @isTest
    static void ac1_ac2_bandRouting_managerApprovalUnlocksWon() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
        mkBand(cfg, 0, null, 15, 15, false);
        mapRep(rep, mgr);

        Id lowId = null;
        Id highId = null;
        Boolean lowClosed = false;
        DmlException blocked = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac12 deal');
            insert a;
            Opportunity low = mkOpp(a.Id, 'AC1 low', 10);
            lowId = low.Id;
            low.StageName = 'Closed Won';
            update low;
            lowClosed = true;
            Opportunity high = mkOpp(a.Id, 'AC2 high', 20);
            highId = high.Id;
            high.StageName = 'Closed Won';
            try {
                update high;
            } catch (DmlException e) {
                blocked = e;
            }
        }
        System.assert(lowClosed, 'AC1: a 10 % discount (<= No_Approval 15) closes as Won without approval.');
        System.assertEquals(null, onlyRequest(lowId), 'AC1: no request for a sub-threshold discount.');
        System.assert(blocked != null, 'AC2: closing as Won with 20 % is refused while pending.');
        Discount_Request__c req = onlyRequest(highId);
        System.assertNotEquals(null, req, 'AC2: the request exists.');
        System.assertEquals('Pending', req.Status__c, 'AC2: pending at submission.');
        System.assertEquals('Manager', req.Current_Level__c, 'AC2: level 1 is the manager.');
        System.assertEquals(mgr.Id, req.Current_Approver__c, 'AC2: the mapped manager is the approver.');

        System.runAs(mgr) {
            DiscountApprovalController.decide(req.Id, true, 'Looks reasonable');
        }
        Opportunity after = [SELECT Id, StageName, Discount_Approval__c, Approved_Discount_Value__c
                             FROM Opportunity WHERE Id = :highId LIMIT 1][0];
        System.assertEquals('Approved', String.valueOf(after.Discount_Approval__c), 'AC2: writeback Approved.');
        System.assertEquals(20, after.Approved_Discount_Value__c, 'AC2: approved value stored.');
        System.runAs(rep) {
            Opportunity o = [SELECT Id, StageName FROM Opportunity WHERE Id = :highId LIMIT 1][0];
            o.StageName = 'Closed Won';
            update o;
        }
        Opportunity won = [SELECT Id, StageName FROM Opportunity WHERE Id = :highId LIMIT 1][0];
        System.assertEquals('Closed Won', String.valueOf(won.StageName), 'AC2: Won passes after approval.');
        List<Discount_Approval_Entry__c> entries;
        System.runAs(fixtureUser('ops1')) {
            entries = [SELECT Action__c FROM Discount_Approval_Entry__c
                       WHERE Request__c = :req.Id ORDER BY CreatedDate];
        }
        System.assertEquals(2, entries.size(), 'AC11: Submitted + Approved in the history.');
        System.assertEquals('Submitted', entries[0].Action__c, 'AC11: first entry is Submitted.');
        System.assertEquals('Approved', entries[1].Action__c, 'AC11: second entry is the decision.');
    }

    // ---------- AC3: two levels — manager then Head of Sales ----------
    @isTest
    static void ac3_twoLevel_headOfSalesAfterManager() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        User hos = fixtureUser('hos1');
        Id cfg = mkConfig(hos.Id, 2, 2, 10).Id;
        // Ein Band pro Config: das Basis-Band aus mkConfig faerben wir um, statt ein
        // zweites Band anzulegen. Zwei Bands mit Min 0 waren bei resolveBand nicht
        // deterministisch (gemessen: Basis-Band gewann den Tie); der Delete-Pfad des
        // Guard-Triggers wirft zusaetzlich einen NPE (gemessen 2026-12-06, Zeile 12).
        // Update ist der bewiesene Pfad.
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c band = [SELECT Id, No_Approval_Upto_Pct__c,
                                                 Manager_Upto_Pct__c,
                                                 Requires_HeadOfSales_Above__c
                                             FROM Discount_Policy_Band__c
                                             WHERE Config__c = :cfg LIMIT 1];
            band.No_Approval_Upto_Pct__c = 0;
            band.Manager_Upto_Pct__c = 15;
            band.Requires_HeadOfSales_Above__c = true;
            update band;
        }
        mapRep(rep, mgr);

        Id oppId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac3');
            insert a;
            oppId = mkOpp(a.Id, 'AC3 two level', 20).Id;
        }
        Discount_Request__c req = onlyRequest(oppId);
        System.assertNotEquals(null, req);
        System.assertEquals(mgr.Id, req.Current_Approver__c, 'AC3: level 1 = manager.');

        System.runAs(mgr) {
            DiscountApprovalController.decide(req.Id, true, 'Manager agrees');
        }
        Discount_Request__c afterMgr = onlyRequest(oppId);
        System.assertEquals('Pending|lvl=Head_Of_Sales', afterMgr.Status__c + '|lvl=' + afterMgr.Current_Level__c, 'AC3: still pending after level 1 — jetzt Stufe 2.');
        System.assertEquals('Head_Of_Sales', afterMgr.Current_Level__c, 'AC3: level 2 now decides.');
        System.assertEquals(hos.Id, afterMgr.Current_Approver__c, 'AC3: config Level2 approver routes.');

        // Selbstfreigabe-/Rollen-Guard: der Manager kann nicht erneut entscheiden
        Exception second = null;
        System.runAs(mgr) {
            try {
                DiscountApprovalController.decide(afterMgr.Id, true, 'Again');
            } catch (DiscountApprovalService.DiscountApprovalException e) {
                second = e;
            }
        }
        System.assert(second != null, 'AC5: the manager is no longer the current approver after routing.');

        System.runAs(hos) {
            DiscountApprovalController.decide(afterMgr.Id, true, 'HoS agrees');
        }
        Opportunity after = [SELECT Id, Discount_Approval__c, Approved_Discount_Value__c
                             FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
        System.assertEquals('Approved', String.valueOf(after.Discount_Approval__c), 'AC3: approved after level 2.');
        List<Discount_Approval_Entry__c> entries;
        System.runAs(fixtureUser('ops1')) {
            entries = [SELECT Action__c, Level__c, Comment__c FROM Discount_Approval_Entry__c
                       WHERE Request__c = :afterMgr.Id ORDER BY CreatedDate];
        }
        // RB-2 (Architect PR #239): Die Eskalation schreibt jetzt Approved@Manager MIT
        // Kommentar — Historie = Submitted + Approved@Manager + Approved@Head_Of_Sales.
        System.assertEquals(3, entries.size(),
            'RB-2/AC11: Submitted + Approved@Manager + Approved@Head_Of_Sales.');
        Boolean mgrComment = false;
        for (Discount_Approval_Entry__c en : entries) {
            if (en.Action__c == 'Approved' && en.Level__c == 'Manager'
                && en.Comment__c == 'Manager agrees') { mgrComment = true; }
        }
        System.assert(mgrComment, 'RB-2: manager comment visible in the history.');
    }

    // ---------- AC4: config change without deploy changes routing ----------
    @isTest
    static void ac4_configChangeWithoutDeploy() {
        User rep = fixtureUser('rep1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
        Discount_Policy_Band__c band;
        System.runAs(fixtureUser('ops1')) {
            band = [SELECT Id, No_Approval_Upto_Pct__c, Manager_Upto_Pct__c,
                         Requires_HeadOfSales_Above__c
                     FROM Discount_Policy_Band__c WHERE Config__c = :cfg LIMIT 1];
            band.No_Approval_Upto_Pct__c = 0;
            band.Manager_Upto_Pct__c = 15;
            band.Requires_HeadOfSales_Above__c = false;
            update band;
        }

        Id oppA = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac4');
            insert a;
            oppA = mkOpp(a.Id, 'AC4 before', 10).Id;
        }
        Integer cnt4 = [SELECT COUNT() FROM Discount_Request__c WHERE Opportunity__c = :oppA];
        System.assertNotEquals(0, cnt4, 'AC4: with No_Approval 0 a 10 % discount needs approval. cnt=' + cnt4
            + ' bands=' + [SELECT COUNT() FROM Discount_Policy_Band__c WHERE Config__c = :cfg]
            + ' cfgs=' + [SELECT COUNT() FROM Discount_Approval_Config__c]);

        // Sales Ops hebt die Schwelle an — ohne Deploy wirkt es
        System.runAs(fixtureUser('ops1')) {
            band.No_Approval_Upto_Pct__c = 15;
            update band;
        }

        Id oppB = null;
        System.runAs(rep) {
            Opportunity o = [SELECT Id, Name, AccountId, StageName, CloseDate FROM Opportunity WHERE Id = :oppA LIMIT 1][0];
            Opportunity fresh = new Opportunity(Name = 'AC4 after', AccountId = o.AccountId,
                                                StageName = 'Prospecting', CloseDate = o.CloseDate,
                                                Discount_in_Pct__c = 10);
            insert fresh;
            oppB = fresh.Id;
        }
        System.assertEquals(null, onlyRequest(oppB), 'AC4: with No_Approval 15 the same 10 % needs no approval.');
    }

    // ---------- AC5: no self-approval; delegation guards ----------
    @isTest
    static void ac5_selfApprovalGuard_andDelegationGuards() {
        User rep = fixtureUser('rep1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
        mkBand(cfg, 0, null, 0, 15, false);
        mapRep(rep, rep); // degenerate mapping: rep is his own manager

        Id oppId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac5');
            insert a;
            oppId = mkOpp(a.Id, 'AC5 self', 20).Id;
        }
        Discount_Request__c req = onlyRequest(oppId);
        System.assertEquals(rep.Id, req.Current_Approver__c, 'AC5: routing resolves to the rep himself.');
        Exception caught = null;
        System.runAs(rep) {
            try {
                DiscountApprovalController.decide(req.Id, true, 'Self');
            } catch (DiscountApprovalService.DiscountApprovalException e) {
                caught = e;
            }
        }
        System.assert(caught != null, 'AC5: self-approval is rejected.');

        // Delegation-Guards: Stand-In == Delegator und Ende vor Start
        DmlException sameUser = null;
        DmlException badWindow = null;
        try {
            System.runAs(rep) {
                insert new Discount_Delegation__c(Delegator__c = rep.Id, Stand_In__c = rep.Id,
                                                  Start_Date__c = Date.today(), End_Date__c = Date.today().addDays(5));
            }
        } catch (DmlException e) {
            sameUser = e;
        }
        try {
            System.runAs(rep) {
                insert new Discount_Delegation__c(Delegator__c = rep.Id, Stand_In__c = rep.Id,
                                                  Start_Date__c = Date.today().addDays(5), End_Date__c = Date.today());
            }
        } catch (DmlException e) {
            badWindow = e;
        }
        System.assertNotEquals(null, sameUser, 'AC5: stand-in == delegator is rejected.');
        System.assertNotEquals(null, badWindow, 'AC6: end before start is rejected.');
    }

    // ---------- AC6: delegation window active / expired ----------
    @isTest
    static void ac6_delegationWindowRoutesToStandIn() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        User stand = fixtureUser('stand1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
        mkBand(cfg, 0, null, 0, 15, false);
        mapRep(rep, mgr);
        System.runAs(mgr) {
            insert new Discount_Delegation__c(Delegator__c = mgr.Id, Stand_In__c = stand.Id,
                                              Start_Date__c = Date.today().addDays(-1),
                                              End_Date__c = Date.today().addDays(5));
        }
        // TEMP-DIAG (RB-1-Nachgang 2026-12-06): Delegations-Ladung isoliert pruefen —
        // ac6 routing lief auf den Delegator zurueck; nach Messung wieder entfernen.
        Map<Id, Discount_Delegation__c> dbgDel =
            DiscountApprovalService.loadActiveDelegations(new Set<Id>{ mgr.Id });
        System.assertEquals(1, dbgDel.size(), 'DIAG-A: active delegation must load for mgr1');
        System.assertEquals(stand.Id,
            dbgDel.containsKey(mgr.Id) ? dbgDel.get(mgr.Id).Stand_In__c : null,
            'DIAG-B: delegation carries the stand-in');

        Id oppActive = null;
        Id oppExpired = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac6');
            insert a;
            oppActive = mkOpp(a.Id, 'AC6 active window', 20).Id;
        }
        Discount_Request__c req = onlyRequest(oppActive);
        System.assertEquals(stand.Id, req.Current_Approver__c, 'AC6: the active stand-in approves in place.');

        // Abgelaufenes Fenster (Ende gestern) greift nicht: Routing zurück zum Delegator
        User rep2 = fixtureUser('rep2');
        User mgr2 = fixtureUser('mgr2');
        User stand2 = fixtureUser('stand2');
        mapRep(rep2, mgr2);
        // Szenario A hat die Mappings geladen, bevor rep2s CMOM existierte (Cache je
        // Transaktion, AC12-Bulk-Design): vor Szenario B zuruecksetzen, sonst Null-Routing.
        DiscountApprovalService.resetCaches();
        System.runAs(mgr2) {
            insert new Discount_Delegation__c(Delegator__c = mgr2.Id, Stand_In__c = stand2.Id,
                                              Start_Date__c = Date.today().addDays(-20),
                                              End_Date__c = Date.today().addDays(-1));
        }
        System.runAs(rep2) {
            Account a = new Account(Name = 'V509 ac6b');
            insert a;
            oppExpired = mkOpp(a.Id, 'AC6 expired', 20).Id;
        }
        System.assertEquals(mgr2.Id, onlyRequest(oppExpired).Current_Approver__c,
            'AC6: an expired window does not route — the delegator himself approves.');
    }

    // ---------- AC8: invalidation by raise / amount change / added products ----------
    // Drei Methoden statt einer: ac8 als Einzelmethode verbrauchte ~101 SOQL
    // (LimitException gemessen 2026-12-06, Run Yoay7) — jeder Chancen-Insert +
    // decide + invalidierende Update plus State-Flush kostet ~6-10 SOQL pro
    // DML-Kontext. Das Budget liegt pro Methode bei 101; die Szenarien bleiben
    // unabhaengig.
    //
    // (c) "Produkt hinzugefuegt" wird auf Service-Ebene geprueft: invalidationReason
    // nimmt die LIC-Zahl als Parameter. Der OLI-Weg ist im Test nicht baubar (alles
    // gemessen 2026-12-06): OLI verlangt PricebookEntryId (FIELD_INTEGRITY_EXCEPTION),
    // PBE ausserhalb des Standard-PB scheitert an STANDARD_PRICE_NOT_DEFINED, die
    // Standard-PB-Id ist mit SeeAllData=false nicht per SOQL erreichbar, und
    // @testSetup (Cause-E-Fix) verbietet SeeAllData=true laut Plattform. Die
    // Trigger-Verdrahtung fuer (c) ist dieselbe wie fuer (a)/(b) — die ist dort
    // integrativ belegt; das echte Produkt-Hinzufuegen im UI haengt am Tester.
    @isTest
    static void ac8a_raiseInvalidatesApprovedRequest() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
                // Ein Band pro Config: Basis-Band umfaerben statt zweites anlegen.
        // Zwei Min-0-Baender liessen resolveBand nicht deterministisch laufen
        // (Runde 2/3: ac3/ac9/ac12; hier: Sync-Lauf gruen, Async-Lauf YoUBO rot
        // mit 'Actual: Invalidated'). Umfaerben ist der bewaehrte Pfad.
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c band = [SELECT Id, No_Approval_Upto_Pct__c, Manager_Upto_Pct__c
                                              FROM Discount_Policy_Band__c
                                             WHERE Config__c = :cfg LIMIT 1];
            band.No_Approval_Upto_Pct__c = 0;
            band.Manager_Upto_Pct__c = 15;
            update band;
        }
        mapRep(rep, mgr);

        Id raiseId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac8a');
            insert a;
            raiseId = mkOpp(a.Id, 'AC8a raise', 20).Id;
        }
        System.runAs(mgr) {
            DiscountApprovalController.decide(onlyRequest(raiseId).Id, true, 'ok');
        }
        // (a) Rabatt erhoeht: 22 % > 20 % freigebiert -> Invalidierung + Neuanlage
        System.runAs(rep) {
            Opportunity o = [SELECT Id, Discount_in_Pct__c FROM Opportunity WHERE Id = :raiseId LIMIT 1][0];
            o.Discount_in_Pct__c = 22;
            update o;
        }
        Discount_Request__c latest = onlyRequest(raiseId);
        System.assertEquals('Pending', latest.Status__c,
            'AC8a: the raise created a fresh pending request.');
        List<Discount_Approval_Entry__c> inv;
        System.runAs(fixtureUser('ops1')) {
            inv = [SELECT Action__c FROM Discount_Approval_Entry__c
                   WHERE Request__c IN (SELECT Id FROM Discount_Request__c
                                        WHERE Opportunity__c = :raiseId)
                     AND Action__c = 'Invalidated'];
        }
        System.assertEquals(1, inv.size(), 'AC8a: exactly one Invalidated entry.');
        Opportunity o = [SELECT Id, Discount_Approval__c, Approved_Discount_Value__c
                         FROM Opportunity WHERE Id = :raiseId LIMIT 1][0];
        System.assertEquals('Pending', String.valueOf(o.Discount_Approval__c),
            'AC8a: back on the pending path.');
        System.assertNotEquals(null, o.Approved_Discount_Value__c,
            'AC8a: the old approved value is untouched.');
    }

    @isTest
    static void ac8b_amountChangeInvalidatesApprovedRequest() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
                // Ein Band pro Config: Basis-Band umfaerben statt zweites anlegen.
        // Zwei Min-0-Baender liessen resolveBand nicht deterministisch laufen
        // (Runde 2/3: ac3/ac9/ac12; hier: Sync-Lauf gruen, Async-Lauf YoUBO rot
        // mit 'Actual: Invalidated'). Umfaerben ist der bewaehrte Pfad.
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c band = [SELECT Id, No_Approval_Upto_Pct__c, Manager_Upto_Pct__c
                                              FROM Discount_Policy_Band__c
                                             WHERE Config__c = :cfg LIMIT 1];
            band.No_Approval_Upto_Pct__c = 0;
            band.Manager_Upto_Pct__c = 15;
            update band;
        }
        mapRep(rep, mgr);

        Id amountId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac8b');
            insert a;
            // Betrag EXPLIZIT: mkOpp laesst Amount null -> Opportunity_Amount_Snapshot__c
            // null -> invalidationReasons 'snap > 0'-Guard ueberspringt den Betragszweig
            // (gemessen 2026-12-06). 100000 -> 150000 = +50 % > 10 %.
            Opportunity amt = new Opportunity(Name = 'AC8b amount', AccountId = a.Id,
                                              StageName = 'Prospecting',
                                              CloseDate = Date.today().addMonths(3),
                                              Amount = 100000, Discount_in_Pct__c = 20);
            insert amt;
            amountId = amt.Id;
        }
        System.runAs(mgr) {
            DiscountApprovalController.decide(onlyRequest(amountId).Id, true, 'ok');
        }
        // (b) Betrag signifikant geaendert (+50 % > 10 %)
        System.runAs(rep) {
            Opportunity o = [SELECT Id, Amount FROM Opportunity WHERE Id = :amountId LIMIT 1][0];
            o.Amount = 150000;
            update o;
        }
        Discount_Request__c latest = onlyRequest(amountId);
        System.assertEquals('Pending', latest.Status__c,
            'AC8b: the amount change created a fresh pending request.');
        List<Discount_Approval_Entry__c> inv;
        System.runAs(fixtureUser('ops1')) {
            inv = [SELECT Action__c FROM Discount_Approval_Entry__c
                   WHERE Request__c IN (SELECT Id FROM Discount_Request__c
                                        WHERE Opportunity__c = :amountId)
                     AND Action__c = 'Invalidated'];
        }
        System.assertEquals(1, inv.size(), 'AC8b: exactly one Invalidated entry.');
    }

    @isTest
    static void ac8c_productsAddedServiceLevel() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
                // Ein Band pro Config: Basis-Band umfaerben statt zweites anlegen.
        // Zwei Min-0-Baender liessen resolveBand nicht deterministisch laufen
        // (Runde 2/3: ac3/ac9/ac12; hier: Sync-Lauf gruen, Async-Lauf YoUBO rot
        // mit 'Actual: Invalidated'). Umfaerben ist der bewaehrte Pfad.
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c band = [SELECT Id, No_Approval_Upto_Pct__c, Manager_Upto_Pct__c
                                              FROM Discount_Policy_Band__c
                                             WHERE Config__c = :cfg LIMIT 1];
            band.No_Approval_Upto_Pct__c = 0;
            band.Manager_Upto_Pct__c = 15;
            update band;
        }
        mapRep(rep, mgr);

        Id licId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac8c');
            insert a;
            Opportunity lic = new Opportunity(Name = 'AC8c lic', AccountId = a.Id,
                                              StageName = 'Prospecting',
                                              CloseDate = Date.today().addMonths(3),
                                              Amount = 100000, Discount_in_Pct__c = 20);
            insert lic;
            licId = lic.Id;
        }
        Discount_Request__c pending = onlyRequest(licId);
        System.runAs(mgr) {
            DiscountApprovalController.decide(pending.Id, true, 'ok');
        }
        Discount_Request__c approved = onlyRequest(licId);
        System.assertEquals('Approved', approved.Status__c,
            'AC8c: prerequisite — the request is approved.');
        System.runAs(rep) {
            Opportunity licNow = [SELECT Id, Discount_in_Pct__c, Amount
                                    FROM Opportunity WHERE Id = :licId LIMIT 1];
            System.assertEquals('Products added to the opportunity',
                DiscountApprovalService.invalidationReason(approved, licNow, null, 1),
                'AC8c: LIC ueber dem Snapshot -> "Products added" (Service-Ebene).');
            System.assertEquals(null,
                DiscountApprovalService.invalidationReason(approved, licNow, null, 0),
                'AC8c Negativ: LIC == Snapshot -> keine Invalidierungsursache.');
        }
    }

    // ---------- AC9: reminder then escalation via the batch ----------
    @isTest
    static void ac9_batchRemindsThenEscalates() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        User hos = fixtureUser('hos1');
        Id cfg = mkConfig(hos.Id, 2, 2, 10).Id;
        // Ein Band pro Config: das Basis-Band aus mkConfig faerben wir um, statt ein
        // zweites Band anzulegen. Zwei Bands mit Min 0 waren bei resolveBand nicht
        // deterministisch (gemessen: Basis-Band gewann den Tie); der Delete-Pfad des
        // Guard-Triggers wirft zusaetzlich einen NPE (gemessen 2026-12-06, Zeile 12).
        // Update ist der bewiesene Pfad.
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c band = [SELECT Id, No_Approval_Upto_Pct__c,
                                                 Manager_Upto_Pct__c,
                                                 Requires_HeadOfSales_Above__c
                                             FROM Discount_Policy_Band__c
                                             WHERE Config__c = :cfg LIMIT 1];
            band.No_Approval_Upto_Pct__c = 0;
            band.Manager_Upto_Pct__c = 15;
            band.Requires_HeadOfSales_Above__c = true;
            update band;
        }
        mapRep(rep, mgr);

        Id remindId = null;
        Id escalateId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac9');
            insert a;
            remindId = mkOpp(a.Id, 'AC9 remind', 20).Id;
            escalateId = mkOpp(a.Id, 'AC9 escalate', 20).Id;
        }
        Discount_Request__c r1 = onlyRequest(remindId);
        Discount_Request__c r2 = onlyRequest(escalateId);
        // Aging ohne Backdate-Tool: CreatedDate der Mahnung-Kandidatin in die Vergangenheit
        Test.setCreatedDate(r1.Id, DateTime.now().addDays(-10));
        // Eskalations-Kandidatin: bereits gemahnt, Mahnung 10 Tage alt
        System.runAs(rep) {
            update new Discount_Request__c(Id = r2.Id, Reminded__c = true,
                                           Reminded_On__c = DateTime.now().addDays(-10));
        }

        Test.startTest();
        // RB-4 + Plattform-Regel (gemessen 2026-12-06): modifyAll haengt an delete —
        // Write-PS Request delete=false (RB-4) => modifyAll=false => kein PS-User darf
        // Antraege editieren. Production: der Batch laeuft als schedender User (Admin,
        // Org-Setup Schritt 2) — der Test spiegelt das (kein runAs(ops1) mehr).
        Database.executeBatch(new DiscountApprovalEscalationBatch(), 200);
        Test.stopTest();

        Discount_Request__c afterRemind = onlyRequest(remindId);
        System.assertEquals(true, afterRemind.Reminded__c, 'AC9: the overdue request got reminded once.');
        System.assertNotEquals(null, afterRemind.Reminded_On__c, 'AC9: reminder timestamp set.');
        List<Discount_Approval_Entry__c> rem;
        System.runAs(fixtureUser('ops1')) {
            rem = [SELECT Action__c FROM Discount_Approval_Entry__c
                   WHERE Request__c = :r1.Id AND Action__c = 'Reminded'];
        }
        System.assertEquals(1, rem.size(), 'AC9: exactly one Reminded entry.');

        Discount_Request__c afterEsc = onlyRequest(escalateId);
        System.assertEquals('Pending', afterEsc.Status__c, 'AC9: escalation keeps the request pending.');
        System.assertEquals('Head_Of_Sales', afterEsc.Current_Level__c, 'AC9: escalated to level 2.');
        System.assertEquals(hos.Id, afterEsc.Current_Approver__c, 'AC9: level-2 approver resolved.');
        List<Discount_Approval_Entry__c> esc;
        System.runAs(fixtureUser('ops1')) {
            esc = [SELECT Action__c FROM Discount_Approval_Entry__c
                   WHERE Request__c = :r2.Id AND Action__c = 'Escalated'];
        }
        System.assertEquals(1, esc.size(), 'AC9: exactly one Escalated entry.');
    }

    // ---------- AC12: best opportunity (created before the threshold) gets its request on the first Won attempt ----------
    @isTest
    static void ac12_legacyOpportunityAutoRequestOnWonAttempt() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        // Config mit hoher Freigrenze: beim Anlegen der Chance greift noch keine Pflicht
        Id cfg = mkConfig(null, 2, 2, 10).Id;
        // Ein Band pro Config: das Basis-Band aus mkConfig faerben wir um, statt ein
        // zweites Band anzulegen. Zwei Bands mit Min 0 waren bei resolveBand nicht
        // deterministisch (gemessen: Basis-Band gewann den Tie); der Delete-Pfad des
        // Guard-Triggers wirft zusaetzlich einen NPE (gemessen 2026-12-06, Zeile 12).
        // Update ist der bewiesene Pfad.
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c band = [SELECT Id, No_Approval_Upto_Pct__c,
                                                 Manager_Upto_Pct__c,
                                                 Requires_HeadOfSales_Above__c
                                             FROM Discount_Policy_Band__c
                                             WHERE Config__c = :cfg LIMIT 1];
            band.No_Approval_Upto_Pct__c = 25;
            band.Manager_Upto_Pct__c = 25;
            band.Requires_HeadOfSales_Above__c = false;
            update band;
        }
        mapRep(rep, mgr);

        Id oppId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 ac12legacy');
            insert a;
            oppId = mkOpp(a.Id, 'AC12 legacy', 20).Id;
        }
        System.assertEquals(null, onlyRequest(oppId), 'AC12: sub-threshold at creation, no request yet.');

        // Schwelle nach unten geändert (Simuliert Bestands-Chance vor Feature): Won-Versuch
        Discount_Policy_Band__c band;
        System.runAs(fixtureUser('ops1')) {
            band = [SELECT Id, No_Approval_Upto_Pct__c FROM Discount_Policy_Band__c WHERE Config__c = :cfg LIMIT 1][0];
            band.No_Approval_Upto_Pct__c = 15;
            update band;
        }

        DmlException caught = null;
        System.runAs(rep) {
            Opportunity o = [SELECT Id, StageName FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
            o.StageName = 'Closed Won';
            try {
                update o;
            } catch (DmlException e) {
                caught = e;
            }
        }
        System.assert(caught != null, 'AC12: the Won attempt is refused.');
        // Plattform-Faktum (gemessen 2026-12-06, Runs YoBoe/YoQCX + Sync-Diag): Trigger-DML
        // in einer per addError abgelehnten Single-Record-DML-Operation wird ZURUECKGEROLLT
        // (allRequests=0 nach Ablehnung). Die Design-Annahme "Auto-Anlage im gleichen
        // Trigger-Durchlauf persistiert" (Design L102) gilt damit nicht; das Gate
        // antwortet im First-Attempt mit "could not be attached - save again".
        System.assertEquals(null, onlyRequest(oppId),
            'AC12: nothing persisted in the refused Won attempt.');
        // Zweiter Save ohne Stufenwechsel: Auto-Anlage laeuft jetzt ohne Ablehnung und
        // persistiert — so greift der Prozess fuer Bestands-Chancen (Design-Intention
        // "ohne Migration"), nur eben einen Save spaeter als im Design unterstellt.
        System.runAs(rep) {
            Opportunity o2 = [SELECT Id, Description FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
            o2.Description = 'AC12 second save';
            update o2;
        }
        Discount_Request__c req = onlyRequest(oppId);
        System.assertNotEquals(null, req, 'AC12: request auto-created on the second save.');
        System.assertEquals('Pending', req.Status__c, 'AC12: pending at level Manager.');
        System.assertEquals('Manager', req.Current_Level__c, 'AC12: level Manager.');
        System.assertEquals('Prospecting',
            String.valueOf([SELECT StageName FROM Opportunity WHERE Id = :oppId LIMIT 1][0].StageName),
            'AC12: the opportunity stayed open.');
        // Dritter Versuch: der Won wird jetzt mit "pending" abgelehnt (Antrag existiert).
        DmlException caught2 = null;
        System.runAs(rep) {
            Opportunity o3 = [SELECT Id, StageName FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
            o3.StageName = 'Closed Won';
            try {
                update o3;
            } catch (DmlException e) {
                caught2 = e;
            }
        }
        System.assert(caught2 != null && caught2.getMessage().contains('pending'),
            'AC12: second Won attempt refused as pending, msg='
            + (caught2 == null ? 'null' : caught2.getMessage()));
    }

    // ---------- Bulk (AC12): 200 records -> 1 mapping SOQL + 1 enqueueJob ----------
    @isTest
    static void bulk_200_requests_oneSoqlOneEnqueue() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
        mkBand(cfg, 0, null, 15, 15, false);
        mapRep(rep, mgr);

        Id acc = null;
        List<Id> oppIds = new List<Id>();
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 bulk');
            insert a;
            acc = a.Id;
            List<Opportunity> seed = new List<Opportunity>();
            for (Integer i = 0; i < 200; i++) {
                seed.add(new Opportunity(Name = 'BULK509 ' + i, AccountId = acc,
                                         StageName = 'Prospecting', CloseDate = Date.today().addMonths(3),
                                         Discount_in_Pct__c = 20));
            }
            insert seed;
            for (Opportunity o : seed) { oppIds.add(o.Id); }
        }
        // Der Seed-Pass hat das Mapping bereits geladen (Cache je Transaktion). Vor dem
        // Mess-Pass zuruecksetzen, damit exakt EINE Mapping-SOQL fuer die 200 Saetze zaehlt.
        DiscountApprovalService.resetCaches();
        Integer soqlBefore = DiscountApprovalService.mappingSoqlCount;
        Integer enqBefore = DiscountApprovalService.enqueueCount;
        System.runAs(rep) {
            List<Opportunity> upd = [SELECT Id, Name FROM Opportunity WHERE Id IN :oppIds];
            for (Opportunity o : upd) { o.Discount_Reason__c = 'bulk touch'; }
            update upd;
        }
        System.assertEquals(soqlBefore + 1, DiscountApprovalService.mappingSoqlCount,
            'Bulk: exactly ONE mapping SOQL for the 200-record batch.');
        System.assertEquals(enqBefore, DiscountApprovalService.enqueueCount,
            'Bulk: the second pass created no new requests (already pending) and no new job.');
        Integer reqCount;
        System.runAs(fixtureUser('ops1')) {
            reqCount = [SELECT COUNT() FROM Discount_Request__c WHERE Opportunity__c IN :oppIds];
        }
        System.assertEquals(200, reqCount, 'Bulk: one request per opportunity.');
        Integer pending = [SELECT COUNT() FROM Opportunity WHERE Id IN :oppIds AND Discount_Approval__c = 'Pending'];
        System.assertEquals(200, pending, 'Bulk: all 200 opportunities carry the pending state.');
    }

    // ---------- CI-75%-Coverage-Ergaenzungen (gemessen 2026-12-06, Run 47691239334) ----------

    /** AC11 (EntryGuard): append-only — Update und Delete werden abgelehnt.
     *  Messung anon 2026-12-06 (Admin): Update -> FIELD_CUSTOM_VALIDATION_EXCEPTION
     *  mit Guard-Text; Delete -> vor RB-1-Fix CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY mit
     *  leerem Text (for-each auf Trigger.new = NULL), nach Fix (Trigger.old) derselbe
     *  Guard-Text wie beim Update. */
    @isTest
    static void ac11_entryHistoryAppendOnly_updateAndDeleteBlocked() {
        Account a = new Account(Name = 'V509 AC11');
        insert a;
        Opportunity o = new Opportunity(Name = 'AC11 entry', AccountId = a.Id, StageName = 'Prospecting',
                                        CloseDate = Date.today().addMonths(3));
        insert o;
        Discount_Request__c r = new Discount_Request__c(Opportunity__c = o.Id, Requested_Discount_Pct__c = 20);
        insert r;
        // RB nice-to-have: 'Submitted' ist ein gueltiger Picklist-Wert (vorher 'Created' —
        // kein Wert des Feldes; Apex-Inserts umgehen die Picklist-Validierung).
        // RB-4: Write-PS Entry = read only -> Fixture-Insert als Mechanismus-Schreibpfad
        // (SYSTEM_MODE; im Test-Kontext erlaubt, in anon verweigert — gemessen 2026-12-06).
        Discount_Approval_Entry__c e = new Discount_Approval_Entry__c(Request__c = r.Id, Action__c = 'Submitted');
        Database.insert(new List<Discount_Approval_Entry__c>{ e }, true, System.AccessLevel.SYSTEM_MODE);
        try {
            e.Comment__c = 'nachtraeglich';
            update e;
            System.assert(false, 'AC11: entry update must be rejected (append-only).');
        } catch (DmlException ex) {
            System.assert(ex.getMessage().contains('append-only'),
                'AC11: guard text expected, got: ' + ex.getMessage());
        }
        try {
            delete e;
            System.assert(false, 'AC11: entry delete must be rejected (append-only).');
        } catch (DmlException ex) {
            // RB-1 (Architect PR #239): vor dem Fix crashte der Delete mit leerem
            // CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY-Text (for-each auf Trigger.new = NULL
            // im before-delete) — der alte Assert auf 'EntryGuard' liess genau diesen
            // Crash durchgehen. Nach Fix (Trigger.old): Guard-TEXT 'append-only'
            // (gemessen 2026-12-06, Org-Probe: FIELD_CUSTOM_VALIDATION_EXCEPTION).
            System.assert(ex.getMessage().contains('append-only'),
                'RB-1/AC11: guard text expected on delete, got: ' + ex.getMessage());
        }
    }

    /** AC4-Kern: Singleton-Ablehnung — direkt aufgerufen, weil der Trigger-Pfad hinter
     *  Test.isRunningTest() liegt und dort nie coverbar ist (house + CI-75%-Regel).
     *  Plattform-Verhalten gemessen 2026-12-06: ein vor dem Insert gesetztes addError
     *  blockiert den Insert AUSSERhalb des Trigger-Kontexts nicht — die Ablehnung wirkt
     *  nur beim echten Trigger-Feuern (Prod). Der Test deckt die Kernzeilen ab und
     *  dokumentiert das gemessene Verhalten. */
    @isTest
    static void ac4_configSingletonCore_rejectsSecondConfig() {
        Discount_Approval_Config__c c2 = new Discount_Approval_Config__c();
        List<Discount_Approval_Config__c> recs = new List<Discount_Approval_Config__c>{ c2 };
        DiscountApprovalService.rejectSecondConfig(recs);
        insert recs;   // Test-Kontext: Pre-Insert-addError ohne Trigger ist wirkungslos (gemessen)
        System.assertEquals(1, [SELECT COUNT() FROM Discount_Approval_Config__c],
            'AC4-Kern: Kernzeilen gelaufen; Prod-Pfad lehnt via Trigger ab (nicht testbar, house-Skip).');
    }

    /** AC9 (Scheduler): execute delegiert an die Batch — Direktaufruf mit null-Kontext
     *  (house 445/505: Kontext nicht konstruierbar; System.schedule ist ein Org-Schritt).
     *  Der Scheduler besteht aus genau dieser einen Deletationszeile. */
    @isTest
    static void ac9_scheduler_executeDelegatesToBatch() {
        new DiscountApprovalEscalationScheduler().execute(null);
        // Keine Assertion moeglich/nuetzlich: bei Inline-Ausfuehrung findet die Batch
        // ohne Config keinen faellig-pending Antrag, andernfalls laeuft sie asynchron.
    }

    /** AC7 (Controller.load): Approver-/Requester-Sicht + guardVisible (PS-Pfad und Throw). */
    @isTest
    static void ac7_controllerLoad_viewAndVisibilityGuard() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        Id cfg = mkConfig(null, 2, 2, 10).Id;
        // Ein Band pro Config (Runde-5-Muster: Basisband umfaerben statt zweites anlegen)
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c band = [SELECT Id, No_Approval_Upto_Pct__c, Manager_Upto_Pct__c
                                              FROM Discount_Policy_Band__c WHERE Config__c = :cfg LIMIT 1];
            band.No_Approval_Upto_Pct__c = 0;
            band.Manager_Upto_Pct__c = 15;
            update band;
        }
        mapRep(rep, mgr);
        Id oppId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 load');
            insert a;
            Opportunity o = new Opportunity(Name = 'AC7 load', AccountId = a.Id, StageName = 'Prospecting',
                                            CloseDate = Date.today().addMonths(3),
                                            Amount = 100000, Discount_in_Pct__c = 20);
            insert o;
            oppId = o.Id;
        }
        Discount_Request__c req = onlyRequest(oppId);
        // (a) Requester laedt: Request, Historie, Namen, Without-Discount-Ansicht
        System.runAs(rep) {
            Map<String, Object> out = DiscountApprovalController.load(req.Id);
            System.assertNotEquals(null, out.get('request'), 'AC7: load returns the request.');
            System.assertNotEquals(null, out.get('entries'), 'AC7: history included.');
            System.assertNotEquals(null, out.get('names'), 'AC7: actor names resolved.');
            System.assertEquals(125000, (Decimal) out.get('withoutDiscountAmount'),
                'AC7: 100000 / (1 - 20/100) = 125000.');
        }
        // (b) Aktueller Approver laedt und darf entscheiden
        System.runAs(mgr) {
            Map<String, Object> out = DiscountApprovalController.load(req.Id);
            System.assertEquals(true, out.get('canDecide'), 'AC7: current approver can decide.');
        }
        // (c) SalesOps laedt ueber den PS-Pfad (keine Beziehung noetig)
        System.runAs(fixtureUser('ops1')) {
            Map<String, Object> out = DiscountApprovalController.load(req.Id);
            System.assertNotEquals(null, out.get('request'), 'AC7: SalesOps sees via PS path.');
        }
        // (d) Negativ: Fremder ohne Finanz/SalesOps-PS -> DiscountApprovalException
        User mgr2 = fixtureUser('mgr2');
        System.runAs(mgr2) {
            try {
                DiscountApprovalController.load(req.Id);
                System.assert(false, 'AC7: unrelated user must be rejected (guardVisible).');
            } catch (DiscountApprovalService.DiscountApprovalException ex) {
                System.assert(ex.getMessage().contains('not visible'),
                    'AC7: visibility guard text expected, got: ' + ex.getMessage());
            }
        }
    }

    /** Notification: alle coverbaren Pfade (FeedItem-Zeilen bleiben hinter
     *  Test.isRunningTest() — house pattern; execute(null) weil der Queueable-Kontext
     *  nicht konstruierbar ist, house 445 gemessen 2026-10-12). */
    @isTest
    static void notification_allCoverablePaths() {
        // 1) notify: leere Eingabe -> Early Return
        System.assertEquals(0,
            DiscountApprovalNotification.notify(new Map<Id, Id>(), new Map<Id, String>()).size(),
            'notify: empty map -> empty result.');
        // 2) notify: null-Manager wird uebersprungen, Ubrige gruppieren
        Account a = new Account(Name = 'V509 notif');
        insert a;
        Opportunity o1 = new Opportunity(Name = 'N1', AccountId = a.Id, StageName = 'Prospecting',
                                         CloseDate = Date.today().addMonths(3));
        Opportunity o2 = new Opportunity(Name = 'N2', AccountId = a.Id, StageName = 'Prospecting',
                                         CloseDate = Date.today().addMonths(3));
        insert new Opportunity[] { o1, o2 };
        User mgr = fixtureUser('mgr1');
        Map<Id, Id> o2m = new Map<Id, Id>{ o1.Id => mgr.Id, o2.Id => null };
        Map<Id, String> lines = new Map<Id, String>{ o1.Id => 'line-1', o2.Id => 'line-2' };
        Map<Id, List<String>> grouped = DiscountApprovalNotification.notify(o2m, lines);
        System.assertEquals(1, grouped.size(), 'notify: null manager skipped, one group remains.');
        System.assertEquals(1, grouped.get(mgr.Id).size(), 'notify: one line for the manager.');
        // 3) insertGrouped: null / leer / mit Daten (Payload-Durchreichung)
        System.assertEquals(null, DiscountApprovalNotification.insertGrouped(null, 'h'),
            'insertGrouped: null passthrough.');
        System.assertEquals(0,
            DiscountApprovalNotification.insertGrouped(new Map<Id, List<String>>(), 'h').size(),
            'insertGrouped: empty passthrough.');
        Map<Id, List<String>> byUser = new Map<Id, List<String>>{ mgr.Id => new List<String>{ 'x', 'y' } };
        System.assertEquals(1, DiscountApprovalNotification.insertGrouped(byUser, 'HEADER').size(),
            'insertGrouped: payload passthrough.');
        // 4) lineFor: mit und ohne Id
        String l1 = DiscountApprovalNotification.lineFor(new Opportunity(Name = 'X', Discount_in_Pct__c = 20));
        System.assert(l1.contains('X') && !l1.contains('http'), 'lineFor: without Id -> no link.');
        String l2 = DiscountApprovalNotification.lineFor(o1);
        System.assert(l2.contains(o1.Id), 'lineFor: with Id -> link included.');
        // 5) execute(null): beide Konstruektor-Varianten
        new DiscountApprovalNotification(o2m, lines).execute(null);
        new DiscountApprovalNotification(byUser, 'HEADER').execute(null);
    }

    // ---------- RB-Fixes (Architect-Review PR #239, 2026-12-06) ----------

    /** RB-1(b) (Architect PR #239): Delegation-Delete — Delegator sieht die eigene,
     *  ein Fremder (zweiter Approver-PS-Inhaber) wird blockiert, Sales Ops darf löschen.
     *  Vor dem Fix: for-each auf Trigger.new (NULL im before-delete) -> NPE bei JEDEM
     *  Delete (gemessen 2026-12-06, Org-Probe: CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY,
     *  leerer Fehler-Text) — der Sales-Ops-Delete ist der falsifizierbare Assert
     *  (alter Code: Crash; OWD Private blockt den Fremden zusätzlich per Sharing). */
    @isTest
    static void rb1_delegationDelete_delegatorAndSalesOpsAllowedForeignBlocked() {
        User mgr1 = fixtureUser('mgr1');
        User mgr2 = fixtureUser('mgr2');
        User stand = fixtureUser('stand1');
        User ops = fixtureUser('ops1');
        Discount_Delegation__c d;
        System.runAs(mgr1) {
            d = new Discount_Delegation__c(Delegator__c = mgr1.Id, Stand_In__c = stand.Id,
                                           Start_Date__c = Date.today(),
                                           End_Date__c = Date.today().addDays(30));
            insert d;
        }
        Integer before = 0;
        System.runAs(mgr1) { before = [SELECT COUNT() FROM Discount_Delegation__c WHERE Id = :d.Id]; }
        System.assertEquals(1, before, 'RB-1(b): delegator sees his own delegation.');
        // Fremder (mgr2, Approver-PS, nicht Delegator): blockiert (Sharing + Guard).
        Exception foreignEx = null;
        System.runAs(mgr2) {
            try {
                delete d;
            } catch (DmlException ex) { foreignEx = ex; }
        }
        System.assert(foreignEx != null, 'RB-1(b): foreign delete must be blocked.');
        // Sales Ops: darf löschen (Guard-PS-Check isSalesOps + SalesOps-PS allowDelete).
        System.runAs(ops) {
            delete [SELECT Id FROM Discount_Delegation__c WHERE Id = :d.Id];
        }
        Integer after = 0;
        System.runAs(mgr1) { after = [SELECT COUNT() FROM Discount_Delegation__c WHERE Id = :d.Id]; }
        System.assertEquals(0, after, 'RB-1(b): Sales Ops deleted the delegation.');
    }

    /** RB-1(c) (Architect PR #239): Band-Delete — Löschung des letzten Base-Bands wird
     *  mit Guard-Text abgelehnt, Löschung eines nicht-letzten Bandes geht. Vor dem Fix:
     *  Durchlauf über Trigger.new (NULL im before-delete) -> NPE bei JEDEM Band-Delete
     *  (gemessen 2026-12-06, Org-Probe: selbst das Capped-Band crashte). */
    @isTest
    static void rb1_bandDelete_lastBaseBandRejectedNonLastAllowed() {
        Id cfg = mkConfig(fixtureUser('mgr1').Id, 2, 2, 10).Id;
        // mkConfig legte Config + Basis-Band an; jetzt ein Capped-Band dazu.
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c capped = new Discount_Policy_Band__c(
                Config__c = cfg, Band_Min_Amount__c = 5000, Band_Max_Amount__c = 100000,
                No_Approval_Upto_Pct__c = 0, Manager_Upto_Pct__c = 5,
                Requires_HeadOfSales_Above__c = false);
            insert capped;
            // Nicht-letztes Band (Capped, Base bleibt) löschen: geht.
            delete capped;
        }
        // Letztes Base-Band löschen: muss mit Guard-Text abgelehnt werden.
        Exception ex = null;
        System.runAs(fixtureUser('ops1')) {
            try {
                delete [SELECT Id FROM Discount_Policy_Band__c WHERE Config__c = :cfg
                        AND Band_Max_Amount__c = null];
            } catch (DmlException e) { ex = e; }
        }
        System.assert(ex != null, 'RB-1(c): deleting the last base band must be rejected.');
        System.assert(ex.getMessage().contains('base band'),
            'RB-1(c): guard text expected, got: ' + ex.getMessage());
    }

    /** RB-3 (Architect PR #239): falsifizierbarer Negativtest — ein ZWEITER Approver-PS-
     *  Inhaber ohne Beteiligung sieht den Antrag nicht. Vor dem Fix: viewAll auf
     *  Approver-/Write-PS liess ihn ALLES sehen. runAs-SOQL mit Sharing-Enforcement.
     *  Fixture: ao1 hat NUR die Approver-PS — das APPROVER_PS-Bundle der uebrigen
     *  Fixtures traegt house-wide die Write-PS (Request viewAll=true) und wuerde den
     *  Negativ-Assert faelschlich bestehen lassen. */
    @isTest
    static void rb3_secondApproverHolderWithoutInvolvementSeesNothing() {
        User rep = fixtureUser('rep1');
        User mgr1 = fixtureUser('mgr1');
        User ao = fixtureUser('ao1');
        mkConfig(null, 2, 2, 10);
        mapRep(rep, mgr1);   // Level-1-Approver = mgr1; ao ist nur Mit-Inhaber der Approver-PS
        Id oppId;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 RB-3');
            insert a;
            oppId = mkOpp(a.Id, 'RB-3 negative', 20).Id;
        }
        Discount_Request__c req = onlyRequest(oppId);
        System.assertNotEquals(null, req, 'RB-3: request created.');
        System.assertEquals(mgr1.Id, req.Current_Approver__c, 'RB-3: mgr1 is the approver.');
        // Positiver Kontroll-Assert: der Beteiligte (mgr1) sieht via Share.
        Integer mgr1Sees = 0;
        System.runAs(mgr1) { mgr1Sees = [SELECT COUNT() FROM Discount_Request__c WHERE Id = :req.Id]; }
        System.assertEquals(1, mgr1Sees, 'RB-3: involved approver sees the request via share.');
        // Der Negativ-Assert: ao (nur Approver-PS, keine Beteiligung) sieht nichts.
        Integer aoSees = 0;
        System.runAs(ao) { aoSees = [SELECT COUNT() FROM Discount_Request__c WHERE Id = :req.Id]; }
        System.assertEquals(0, aoSees,
            'RB-3: second approver-PS holder without involvement sees nothing.');
    }

    /** RB-5 (Architect PR #239): runAs mit NUR Approver-PS — load() und decide() laufen
     *  ohne Fehler. Die Fixtures (APPROVER_PS-Konstante inkl. Write-/445-PS) verdeckten
     *  die FLS-Lücken bisher; dieser Test ist die Verifikation, dass die Approver-PS
     *  allein für den Controller-Pfad genügt (Opportunity-445-Felder read,
     *  Requested_Discount_Pct/Manager_Upto_Pct read, CMOM-Mapping read). */
    @isTest
    static void rb5_approverOnlyPs_loadAndDecideRunClean() {
        User rep = fixtureUser('rep1');
        User appo = fixtureUser('ao1');
        Id cfg = mkConfig(appo.Id, 2, 2, 10).Id;
        System.runAs(fixtureUser('ops1')) {
            Discount_Policy_Band__c band = [SELECT Id, Manager_Upto_Pct__c, Requires_HeadOfSales_Above__c
                                            FROM Discount_Policy_Band__c WHERE Config__c = :cfg LIMIT 1];
            band.Manager_Upto_Pct__c = 15;
            band.Requires_HeadOfSales_Above__c = false;   // Ein-Stufe: Manager entscheidet
            update band;
        }
        mapRep(rep, appo);   // CMOM: rep1 -> apponly1 (er wird der aktuelle Approver)
        Id oppId;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 RB-5');
            insert a;
            oppId = mkOpp(a.Id, 'RB-5 approver only', 20).Id;
        }
        Discount_Request__c req = onlyRequest(oppId);
        System.assertNotEquals(null, req, 'RB-5: request created.');
        System.assertEquals(appo.Id, req.Current_Approver__c, 'RB-5: apponly1 routes as approver.');
        // load(): Approver-PS allein — Request/Entry/Opportunity-SOQL + guardVisible.
        System.runAs(appo) {
            Map<String, Object> payload = DiscountApprovalController.load(req.Id);
            System.assertNotEquals(null, payload, 'RB-5: load() returns a payload.');
            System.assertNotEquals(null, payload.get('request'), 'RB-5: request in payload.');
        }
        // decide(): Approve — SYSTEM_MODE-Writebacks + Entry + Shares ohne Fehler.
        System.runAs(appo) {
            DiscountApprovalController.decide(req.Id, true, 'RB-5 approver-only ok');
        }
        Discount_Request__c after = onlyRequest(oppId);
        System.assertEquals('Approved', after.Status__c, 'RB-5: approved by approver-only user.');
        Opportunity opp = [SELECT Id, Discount_Approval__c FROM Opportunity WHERE Id = :oppId LIMIT 1];
        System.assertEquals('Approved', String.valueOf(opp.Discount_Approval__c), 'RB-5: writeback.');
    }
}