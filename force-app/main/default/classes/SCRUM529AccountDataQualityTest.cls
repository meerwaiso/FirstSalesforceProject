/**
 * [SCRUM-529] Functional tests for the account data quality score:
 * score computation, gaps list, trigger coverage (account fields, contact
 * insert/email-removal/delete/move), weight config + async rebuild (AC8),
 * rebuilder backfill (go-live AC), governor limits (bulk), loadFailed
 * resilience (AC3 hard rule) and the formula flag.
 *
 * House pattern SCRUM516LeadScoreTest (live, green in CI):
 *   - baseSetup() is SOQL ONLY (MIXED_DML house rule, SCRUM487 shape): every
 *     SETUP write (User, PermissionSetAssignment, test-local PS) runs first in
 *     system context; EVERY non-setup write (config fixtures, account/contact
 *     business DML) then runs INSIDE a runAs(admin) savepoint or runAs(user);
 *   - ONE bulk insert per fixture list = ONE trigger firing (house bulk rule);
 *   - Test.startTest/stopTest ONCE per method (2nd pair -> FinalException);
 *   - clearConfig() first: the live Test-Org may hold the "Standard" record
 *     once Sales Ops creates it — fixtures must own the config table.
 *
 * Grants under test: none here (FLS lives in SCRUM529AccountDataQualityFlsTest).
 *
 * Data-setup user (house SCRUM521 pattern, user directive 2026-12-14): every
 * business DML runs inside runAs(dataUser()) — a temp Standard-User-profile
 * user holding BOTH SCRUM529 Permission Sets, assigned via setup DML in
 * system context (the runAs subject is evaluated BEFORE the block, so the
 * User/PSA inserts never land inside a runAs — MixedDML-safe). The
 * Prod-validation runner holds NO permission sets, and the service's
 * config-visibility gate (ADR-8) would then skip scoring for it — the tests
 * were green only where the runner happened to carry the Read-PS (Test-Org)
 * and red in Prod validation. dataUser() makes the config readable wherever
 * the PS metadata exists (Test-Org: deployed; Prod validation: staged).
 *
 * @author developer-agent
 * @date 2026-12-14
 */
@isTest
public class SCRUM529AccountDataQualityTest {

    private static Profile stdUser;
    private static User dataUserObj;

    private static void baseSetup() {
        // SOQL only — no DML here (MIXED_DML house rule).
        stdUser = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    }

    private static Id lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(!found.isEmpty(),
            'precondition: Permission Set ' + psName
                + ' must be deployed (Test-Org) / staged (Prod validation)');
        return found[0].Id;
    }

    // House SCRUM521 pattern: the data-setup user HOLDS the SCRUM529
    // Permission Sets. SETUP DML (User + both PSAs) runs first in system
    // context; every business DML then runs inside runAs(dataUser()) so the
    // service's config-visibility gate sees readable config fields — in
    // Test-Org AND in Prod validation (whose runner holds no PS at all).
    private static User dataUser() {
        if (dataUserObj == null) {
            String stamp = String.valueOf(DateTime.now().getTime());
            User u = new User(
                ProfileId = stdUser.Id,
                LastName = 'SCRUM-529 Data',
                Alias = 's529data',
                Email = 'scr529data_' + stamp + '@example.invalid',
                Username = 'scr529data_' + stamp + '@example.invalid',
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US',
                TimeZoneSidKey = 'Europe/Berlin');
            insert u; // setup DML — first, system context
            insert new PermissionSetAssignment(
                AssigneeId = u.Id,
                PermissionSetId = lookupPs('SCRUM529_AccountDataQuality_Read'));
            insert new PermissionSetAssignment(
                AssigneeId = u.Id,
                PermissionSetId = lookupPs('SCRUM529_AccountDataQuality_Config'));
            dataUserObj = u;
        }
        return dataUserObj;
    }

    private static void clearConfig() {
        // Clean slate for the fixtures: without a config record the service
        // uses the defaults (20 per element) — most tests assume that. Both
        // orgs hold an EMPTY config table today (Test-Org: storage full;
        // Prod pre-release: object new), so the DELETE stays dormant. The
        // dataUser's Config-PS grants Read/Create/Edit but NOT Delete — a
        // non-empty table would need an admin context (documented limit).
        List<Data_Quality_Config__c> rows = [SELECT Id FROM Data_Quality_Config__c];
        if (!rows.isEmpty()) {
            DELETE rows;
        }
    }

    private static Account mkAccount(String name, String industry,
                                     String website, String phone,
                                     Boolean fullAddress) {
        Account a = new Account(Name = name);
        if (industry != null) { a.Industry = industry; }
        if (website != null) { a.Website = website; }
        if (phone != null) { a.Phone = phone; }
        if (fullAddress) {
            // The billing address on Account is Billing* — plain Street/City
            // do not exist on Account (measured compile error 2026-12-14).
            a.BillingStreet = 'Hauptstr. 1';
            a.BillingCity = 'Muenchen';
            a.BillingPostalCode = '80331';
            a.BillingCountry = 'Germany';
        }
        return a;
    }

    private static Account requery(Id accountId) {
        return [SELECT Id, Name, Industry, Website, Phone, BillingStreet,
                       BillingCity, BillingPostalCode, BillingCountry,
                       Data_Quality_Score__c, Data_Quality_Luecken__c,
                       Data_Quality_Anzeige__c
                FROM Account WHERE Id = :accountId];
    }

    // ----------------------------------------------------------------------
    // AC1: all five elements present -> 100, gaps empty, flag empty
    // ----------------------------------------------------------------------
    @isTest
    static void insert_allFiveElements_score100_noGaps() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id accId;
        System.runAs(dataUser()) {
            Account a = mkAccount('TEST-529-ALL', 'Technology',
                                  'https://example.com', '+49 89 1234', true);
            insert a;
            accId = a.Id;
            insert new Contact(LastName = 'Mueller', AccountId = accId,
                               Email = 'mueller@example.com');
        }
        Account check = requery(accId);
        System.assertEquals(100, check.Data_Quality_Score__c,
            'AC1: all five elements -> 100');
        // Measured 2026-12-14: an empty string written to a Text field comes
        // back as null — "empty" is blank, not ''.
        System.assert(String.isBlank(check.Data_Quality_Luecken__c),
            'AC1: nothing missing -> gaps list blank, got '
            + check.Data_Quality_Luecken__c);
        // Same '' -> null normalization as above, and the formula evaluates
        // to '' for score >= 50 (measured 2026-12-14).
        System.assert(String.isBlank(check.Data_Quality_Anzeige__c),
            'score 100 -> no incomplete flag, got ' + check.Data_Quality_Anzeige__c);
    }

    // ----------------------------------------------------------------------
    // Two of five present -> 40 (< 50) and the gaps list names exactly the
    // three missing elements in the house vocabulary.
    // ----------------------------------------------------------------------
    @isTest
    static void insert_twoElements_score40_gapsListed() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id accId;
        System.runAs(dataUser()) {
            Account a = mkAccount('TEST-529-TWO', 'Technology',
                                  null, '+49 89 1234', false);
            insert a;
            accId = a.Id;
        }
        Account check = requery(accId);
        System.assertEquals(40, check.Data_Quality_Score__c,
            '2 of 5 default weights -> round(100*40/100) = 40');
        System.assertEquals('Website, Rechnungsadresse, Kontakt',
            check.Data_Quality_Luecken__c,
            'gaps list names the missing elements (German labels)');
        System.assertEquals('UNVOELLLSTAENDIG', check.Data_Quality_Anzeige__c,
            'score < 50 -> incomplete flag set');
    }

    // ----------------------------------------------------------------------
    // Nothing present -> 0 and all five gaps listed.
    // ----------------------------------------------------------------------
    @isTest
    static void insert_nothing_score0_allFiveGaps() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id accId;
        System.runAs(dataUser()) {
            Account a = new Account(Name = 'TEST-529-EMPTY');
            insert a;
            accId = a.Id;
        }
        Account check = requery(accId);
        System.assertEquals(0, check.Data_Quality_Score__c,
            'no elements -> score 0');
        System.assertEquals('Branche, Website, Telefon, Rechnungsadresse, Kontakt',
            check.Data_Quality_Luecken__c, 'all five gaps listed');
    }

    // ----------------------------------------------------------------------
    // AC3: a relevant account field change recomputes the score.
    // ----------------------------------------------------------------------
    @isTest
    static void update_industryAdded_scoreRises() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id accId;
        System.runAs(dataUser()) {
            Account a = new Account(Name = 'TEST-529-UPD');
            insert a;
            accId = a.Id;
        }
        System.assertEquals(0, requery(accId).Data_Quality_Score__c,
            'precondition: bare account scores 0');
        System.runAs(dataUser()) {
            Account a = requery(accId);
            a.Industry = 'Technology';
            update a;
        }
        Account check = requery(accId);
        System.assertEquals(20, check.Data_Quality_Score__c,
            'AC3: industry added -> 20/100');
        System.assertNotEquals(null, check.Data_Quality_Luecken__c);
        System.assertEquals(false,
            check.Data_Quality_Luecken__c.contains('Branche'),
            'Branche is no longer a gap');
    }

    // ----------------------------------------------------------------------
    // Update-storm damping: an update of an IRRELEVANT field must not cause
    // any service DML. Proven via Limits inside a startTest/stopTest window
    // (a probe that can actually fail).
    // ----------------------------------------------------------------------
    @isTest
    static void update_irrelevantField_noServiceWrite() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id accId;
        System.runAs(dataUser()) {
            Account a = mkAccount('TEST-529-IRREL', 'Technology',
                                  'https://example.com', '+49 89 1234', true);
            insert a;
            accId = a.Id;
        }
        // Damping-gate proof at handler level, called DIRECTLY: an irrelevant
        // old-vs-new delta must issue no DML and no query. Measured
        // 2026-12-14 why absolute Limits counts cannot be used around a
        // trigger-driven update: System.runAs itself consumes ONE DML
        // statement count (an empty runAs block shows +1), and the SCRUM-497
        // duplicate guard queries candidates on every account update — so a
        // Name-only update inside runAs legitimately reads 2 DML + 2 queries
        // with the service completely inert. The direct call shows 0/0.
        Account full = [SELECT Id, Name, Industry, Website, Phone, BillingStreet,
                               BillingCity, BillingPostalCode, BillingCountry,
                               Data_Quality_Score__c, Data_Quality_Luecken__c
                        FROM Account WHERE Id = :accId];
        Account renamed = full.clone();
        renamed.Name = 'TEST-529-IRREL-3';
        // Gates INSIDE the runAs block: System.runAs itself consumes one DML
        // statement count (measured 2026-12-14) — measuring across the block
        // boundary would charge that to the handler. The service is active
        // for dataUser (config readable), so 0/0 here is the real damping
        // proof, not a loadFailed artefact.
        System.runAs(dataUser()) {
            Integer dmlGate = Limits.getDmlStatements();
            Integer qGate = Limits.getQueries();
            AccountDataQualityHandler.handleAfterUpdate(
                new List<Account>{renamed},
                new Map<Id, Account>{full.Id => full});
            System.assertEquals(0, Limits.getDmlStatements() - dmlGate,
                'irrelevant change: handler issues no DML');
            System.assertEquals(0, Limits.getQueries() - qGate,
                'irrelevant change: handler issues no query');
        }
        Integer scoreBefore = requery(accId).Data_Quality_Score__c.intValue();
        System.assertEquals(80, scoreBefore,
            'precondition: 4 of 5 elements (no contact) -> 80, written by the insert trigger');
        System.runAs(dataUser()) {
            update new Account(Id = accId, Name = 'TEST-529-IRREL-2');
        }
        System.assertEquals(scoreBefore, requery(accId).Data_Quality_Score__c.intValue(),
            'Name-only update leaves the stored score untouched');
    }

    // ----------------------------------------------------------------------
    // AC: contact lifecycle — insert with email raises the score, removing
    // the email drops it, deleting the contact drops it.
    // ----------------------------------------------------------------------
    @isTest
    static void contactInsert_email_scoreRises() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id accId;
        System.runAs(dataUser()) {
            Account a = mkAccount('TEST-529-CON1', 'Technology',
                                  null, null, false);
            insert a;
            accId = a.Id;
        }
        System.assertEquals(20, requery(accId).Data_Quality_Score__c,
            'precondition: only Branche -> 20');
        Id conId;
        System.runAs(dataUser()) {
            Contact c = new Contact(LastName = 'Schmidt', AccountId = accId,
                                    Email = 'schmidt@example.com');
            insert c;
            conId = c.Id;
        }
        System.assertEquals(40, requery(accId).Data_Quality_Score__c,
            'contact with email -> Kontakt element present -> 40');

        // Email removed -> element gone again.
        System.runAs(dataUser()) {
            Contact c = new Contact(Id = conId, Email = null);
            update c;
        }
        System.assertEquals(20, requery(accId).Data_Quality_Score__c,
            'email removed -> score drops back to 20');

        // Re-add, then delete the contact entirely.
        System.runAs(dataUser()) {
            Contact c = new Contact(Id = conId, Email = 'schmidt@example.com');
            update c;
            delete new Contact(Id = conId);
        }
        System.assertEquals(20, requery(accId).Data_Quality_Score__c,
            'contact deleted -> score drops back to 20');
    }

    // ----------------------------------------------------------------------
    // AC: moving a contact to another account updates old AND new account.
    // ----------------------------------------------------------------------
    @isTest
    static void contactMoved_updatesOldAndNewAccount() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id accA; Id accB; Id conId;
        System.runAs(dataUser()) {
            Account a = mkAccount('TEST-529-A', 'Technology',
                                  null, null, false);
            Account b = new Account(Name = 'TEST-529-B');
            insert new List<Account>{a, b}; // ONE bulk insert
            accA = a.Id;
            accB = b.Id;
            Contact c = new Contact(LastName = 'Oezcan', AccountId = accA,
                                    Email = 'o@example.com');
            insert c;
            conId = c.Id;
        }
        System.assertEquals(40, requery(accA).Data_Quality_Score__c,
            'precondition: A has Branche+Kontakt -> 40');
        System.assertEquals(0, requery(accB).Data_Quality_Score__c,
            'precondition: B is bare -> 0');
        System.runAs(dataUser()) {
            Contact c = new Contact(Id = conId, AccountId = accB);
            update c;
        }
        System.assertEquals(20, requery(accA).Data_Quality_Score__c,
            'A lost the contact -> 20');
        System.assertEquals(20, requery(accB).Data_Quality_Score__c,
            'B gained the contact element -> 20');
    }

    // ----------------------------------------------------------------------
    // AC8/config: a weight change re-scores everything (DataQualityConfig-
    // Trigger enqueues the rebuild; startTest/stopTest runs it synchronously).
    // ----------------------------------------------------------------------
    @isTest
    static void weightsChanged_rebuildRescoresAccounts() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id accId;
        System.runAs(dataUser()) {
            Account a = mkAccount('TEST-529-W', 'Technology',
                                  null, null, false);
            insert a;
            accId = a.Id;
        }
        System.assertEquals(20, requery(accId).Data_Quality_Score__c,
            'precondition: default weights -> Branche alone = 20');
        Test.startTest();
        System.runAs(dataUser()) {
            insert new Data_Quality_Config__c(
                Name = 'Standard',
                Punkte_Branche__c = 40, Punkte_Website__c = 10,
                Punkte_Telefon__c = 10, Punkte_Adresse__c = 10,
                Punkte_Kontakt__c = 30);
        }
        Test.stopTest();
        System.assertEquals(40, requery(accId).Data_Quality_Score__c,
            'AC8: weights 40/100 for Branche alone -> 40 after rebuild');
    }

    // ----------------------------------------------------------------------
    // Go-live backfill (AC): the Rebuilder heals accounts whose score was
    // wiped, and a second pass changes nothing (idempotent).
    // ----------------------------------------------------------------------
    @isTest
    static void rebuilder_backfillsAndIsIdempotent() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        Id a1; Id a2; Id a3;
        System.runAs(dataUser()) {
            // Names deliberately unrelated: the SCRUM-497 duplicate guard
            // pairs similar account names and enqueues one queueable per
            // paired account — a batch-context transaction survives at most
            // ONE such enqueue (measured 2026-12-14, "Too many queueable
            // jobs added to the queue: 2"), which killed the first run of
            // this test because RB1/RB2/RB3 all paired with each other.
            Account x = mkAccount('Aldenheim Metall', null, null, null, false);
            Account y = mkAccount('Bergisch Gartenbau', 'Technology',
                                  'https://bg.example.com', null, false);
            Account z = mkAccount('Cuxhaven Logistik', 'Technology',
                                  'https://cx.example.com', '+49 89 1', true);
            insert new List<Account>{x, y, z}; // ONE bulk insert
            a1 = x.Id; a2 = y.Id; a3 = z.Id;
            // Wipe the scores to simulate legacy records from before go-live.
            update new List<Account>{
                new Account(Id = a1, Data_Quality_Score__c = null,
                            Data_Quality_Luecken__c = null),
                new Account(Id = a2, Data_Quality_Score__c = null,
                            Data_Quality_Luecken__c = null),
                new Account(Id = a3, Data_Quality_Score__c = null,
                            Data_Quality_Luecken__c = null)};
        }
        System.assertEquals(null, requery(a1).Data_Quality_Score__c,
            'precondition: scores wiped');
        Test.startTest();
        // Batch context is captured at START (house 521 measurement): the
        // starter must hold the Read-PS, else the batch's config gate fails.
        System.runAs(dataUser()) {
            Database.executeBatch(new AccountDataQualityRebuilder(), 200);
        }
        Test.stopTest();
        System.assertEquals(0, requery(a1).Data_Quality_Score__c,
            'backfill heals the bare account to 0');
        System.assertEquals(40, requery(a2).Data_Quality_Score__c,
            'backfill: Branche+Website -> 40');
        System.assertEquals(80, requery(a3).Data_Quality_Score__c,
            'backfill: Branche+Website+Telefon+Adresse -> 80');
        // Idempotency: a second pass (synchronous, no 2nd startTest) changes
        // nothing — the service only DMLs on real changes.
        Integer processed;
        System.runAs(dataUser()) {
            processed = AccountDataQualityService.recomputeAll();
        }
        System.assert(processed >= 3, 'recomputeAll processed the stock');
        System.assertEquals(0, requery(a1).Data_Quality_Score__c);
        System.assertEquals(40, requery(a2).Data_Quality_Score__c);
        System.assertEquals(80, requery(a3).Data_Quality_Score__c,
            'idempotent: second pass keeps the scores');
    }

    // ----------------------------------------------------------------------
    // Governor limits (design ADR-7): 200 accounts + 400 contacts in ONE
    // bulk insert each must not produce per-record SOQL/DML.
    // ----------------------------------------------------------------------
    @isTest
    static void bulk_200Accounts_400Contacts_lowQueryCount() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 200; i++) {
            accounts.add(mkAccount('TEST-529-BULK-' + i,
                                   Math.mod(i, 2) == 0 ? 'Technology' : null,
                                   null, null, false));
        }
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 400; i++) {
            contacts.add(new Contact(
                LastName = 'Bulk' + i,
                AccountId = accounts.get(Math.mod(i, 200)).Id, // set after insert below
                Email = 'bulk' + i + '@example.com'));
        }
        Integer queries; Integer dml;
        Test.startTest();
        System.runAs(dataUser()) {
            insert accounts; // ONE bulk insert = ONE trigger firing
            for (Integer i = 0; i < contacts.size(); i++) {
                contacts[i].AccountId = accounts.get(Math.mod(i, 200)).Id;
            }
            insert contacts; // ONE bulk insert
        }
        Test.stopTest();
        // Non-vacuous (measured 2026-12-14): the score field default is 0, so
        // "score != null" would pass even with the service inert. Luecken is
        // only ever written by the service and is non-blank for every one of
        // these fixtures (each account misses at least three elements).
        Integer scored = [SELECT COUNT() FROM Account
                          WHERE Name LIKE 'TEST-529-BULK-%'
                            AND Data_Quality_Luecken__c != null];
        System.assertEquals(200, scored, 'every seeded account carries a service-written gaps list');
        queries = Limits.getQueries();
        dml = Limits.getDmlStatements();
        System.assert(queries <= 6,
            'bulk: no SOQL per record, got ' + queries + ' queries');
        System.assert(dml <= 5,
            'bulk: no DML per record, got ' + dml + ' statements');
    }

    // ----------------------------------------------------------------------
    // AC3 hard rule + ADR-8: a user who cannot read the config (no PS on the
    // config object) still saves the account — the service writes NOTHING
    // (loadFailed path) and the save survives.
    // ----------------------------------------------------------------------
    @isTest
    static void loadFailed_userWithoutConfigRead_saveSurvives_noScoreWritten() {
        baseSetup();
        // ---- setup DML first (house MIXED_DML rule) ----
        // No test-local PS needed: the Standard User profile carries
        // object-level Account access (precondition asserted below); what the
        // user LACKS is any access to Data_Quality_Config__c — exactly the
        // loadFailed condition. (House pattern: no DML-created PermissionSets;
        // none exists in the repo.)
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdUser.Id,
            LastName = 'SCRUM-529 NoCfg',
            Alias = 's529ncfg',
            Email = 'scr529ncfg_' + stamp + '@example.invalid',
            Username = 'scr529ncfg_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin');
        insert u;
        // ---- business DML ----
        System.runAs(dataUser()) { clearConfig(); }
        Boolean accAccessible;
        System.runAs(u) { accAccessible = Account.SObjectType.getDescribe().isAccessible(); }
        System.assert(accAccessible,
            'Precondition: the Standard User must have Account object access, '
            + 'else the insert below fails on CRUD, not testing loadFailed.');
        Id accId;
        System.runAs(u) {
            // Would score 80 with readable config (4 of 5 elements) — must
            // NOT be written because the config is unreadable for this user.
            Account a = mkAccount('TEST-529-LF', 'Technology',
                                  'https://example.com', '+49 89 1234', true);
            insert a; // must not throw (AC3 hard rule)
            accId = a.Id;
        }
        Account check = requery(accId);
        System.assert(check.Data_Quality_Score__c == null
                      || check.Data_Quality_Score__c.intValue() != 80,
            'loadFailed: no score written for a config-blind user, got '
            + check.Data_Quality_Score__c);
    }

    /**
     * [SCRUM-529] User directive 2026-12-14: a mass insert or update of 200
     * accounts or contacts must not enqueue more than one job per
     * transaction. Worst-case fixtures: 40 clusters of 5 accounts sharing
     * one website (websiteRuleHit pairs inside every cluster, none across
     * clusters), so the 497 guard sees pairs in EVERY phase. The scoring
     * service itself enqueues nothing — it writes synchronously; the only
     * legitimate job is the guard's ONE per-transaction duplicate
     * notification (shared flag in CustomerDuplicateService, measured:
     * +1 insert, +1 update-with-nested-service-write, +0 same-tx contact).
     * Limits.getQueueableJobs() counts System.enqueueJob (+1 measured) but
     * NOT Database.executeBatch (+0 measured).
     */
    @isTest
    static void bulk_200_maxOneJobPerTransaction() {
        baseSetup();
        System.runAs(dataUser()) { clearConfig(); }
        List<Account> accounts = new List<Account>();
        for (Integer c = 0; c < 40; c++) {
            for (Integer e = 0; e < 5; e++) {
                accounts.add(mkAccount('TEST-529-ONE-C' + c + '-' + e,
                                       null,
                                       'https://cluster-' + c + '.example.com',
                                       null, false));
            }
        }
        Test.startTest();
        Integer total = Limits.getQueueableJobs();
        // P1: bulk insert of 200 accounts — clustered pairs everywhere
        System.runAs(dataUser()) { insert accounts; }
        Integer p1 = Limits.getQueueableJobs() - total;
        // P2: bulk update of 200 accounts — Industry is relevant, every
        // score changes, the service re-writes every account
        List<Account> upd = [SELECT Id, Industry FROM Account
                             WHERE Name LIKE 'TEST-529-ONE-%'];
        for (Account a : upd) { a.Industry = 'Technology'; }
        Integer before2 = Limits.getQueueableJobs();
        System.runAs(dataUser()) { update upd; }
        Integer p2 = Limits.getQueueableJobs() - before2;
        // Non-vacuous: "no enqueues" must not hide an inert service —
        // the guard-free Luecken field proves the writes happened.
        Integer scored = [SELECT COUNT() FROM Account
                          WHERE Name LIKE 'TEST-529-ONE-%'
                            AND Data_Quality_Luecken__c != null];
        System.assertEquals(200, scored, 'service wrote every account in P2');
        // P3: bulk insert of 200 contacts with email -> every account
        // score rises -> the service re-writes all 200 accounts
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 200; i++) {
            contacts.add(new Contact(LastName = 'One' + i,
                                     Email = 'one' + i + '@example.com',
                                     AccountId = accounts.get(i).Id));
        }
        Integer before3 = Limits.getQueueableJobs();
        System.runAs(dataUser()) { insert contacts; }
        Integer p3 = Limits.getQueueableJobs() - before3;
        // P4: bulk update of 200 contacts — LastName only; neither Email
        // nor AccountId changes, so the contact trigger must not collect
        // anything and the service must not write
        for (Contact c : contacts) { c.LastName = 'Two' + c.LastName.substring(3); }
        Integer before4 = Limits.getQueueableJobs();
        System.runAs(dataUser()) { update contacts; }
        Integer p4 = Limits.getQueueableJobs() - before4;
        // P5: bulk delete of the 200 contacts -> scores drop -> service
        // re-writes all 200 accounts
        Integer before5 = Limits.getQueueableJobs();
        System.runAs(dataUser()) { delete contacts; }
        Integer p5 = Limits.getQueueableJobs() - before5;
        Integer txJobs = Limits.getQueueableJobs() - total;
        Test.stopTest();
        System.assert(p1 <= 1, 'P1 bulk insert 200 accounts: at most one job per transaction, got ' + p1);
        System.assert(p2 <= 1, 'P2 bulk update 200 accounts: at most one job per transaction, got ' + p2);
        System.assert(p3 <= 1, 'P3 bulk insert 200 contacts: at most one job per transaction, got ' + p3);
        System.assertEquals(0, p4, 'P4 irrelevant contact update: no job and no service write');
        System.assert(p5 <= 1, 'P5 bulk delete 200 contacts: at most one job per transaction, got ' + p5);
        System.assert(txJobs <= 1, 'whole transaction (5 bulk phases): at most one job, got ' + txJobs);
        // End state proves the delete re-scored: contacts gone -> the
        // Kontakt element is lost -> 40 (website + industry) remains
        Account after = requery(accounts.get(0).Id);
        System.assertEquals(40, after.Data_Quality_Score__c.intValue(),
            'P5 contact delete re-scored the account down, got '
            + after.Data_Quality_Score__c);
    }

    /**
     * SCRUM-529 Prod-validation diagnostic. The drift-gate runs at heads
     * 4557c8a and 46f37cc zeroed EVERY score in Prod validation while
     * Test-Org stayed green (36/36, 55/55) — the AC3 catches keep saves
     * alive and swallowed the real error with them. SCRUM516LeadScoreTest
     * (same shape: score field editable=false, trigger-driven service
     * write) PASSED the same Prod validation, so the design is not the
     * cause. This method passes silently where the service writes
     * (Test-Org) and fails with the captured state where it does not, so
     * the drift-gate log NAMES the Prod cause: hInv=0 -> the trigger never
     * fired; hErr -> the handler caught something; att/wf/wErr -> the
     * write was attempted and refused (with why); loadFailed -> the config
     * query died. Remove once the Prod cause is fixed or ticketed.
     */
    @IsTest
    static void diagnostic_serviceWritePath_visibleWhereScoresStayZero() {
        baseSetup();
        Account a = mkAccount('TEST-529-DIAG-1', 'Technology', null, null, false);
        // Under the PS-holding data user the service MUST write — the
        // Prod-validation cause (runner without config FLS -> loadFailed,
        // measured run 49306238473) is gone for this class via dataUser().
        System.runAs(dataUser()) {
            insert a;
        }
        Account back = requery(a.Id);
        // Apex String.valueOf(null) returns NULL (unlike Java) — the message
        // is evaluated even when the assert passes, so null-check explicitly
        // (measured NPE on line 588, run 707WU00001aS12r).
        String hErr = AccountDataQualityHandler.lastHandlerFailure;
        String wErr = AccountDataQualityService.lastWriteFailure;
        System.assertEquals(20, back.Data_Quality_Score__c,
            'diag hErr=' + (hErr == null ? 'none' : hErr.left(110))
            + ' | wErr=' + (wErr == null ? 'none' : wErr.left(110))
            + ' | hInv=' + AccountDataQualityHandler.handlerInvocations
            + ' inv=' + AccountDataQualityService.computeInvocations
            + ' att=' + AccountDataQualityService.writeAttempts
            + ' wf=' + AccountDataQualityService.writeFailures
            + ' loadFailed=' + AccountDataQualityService.loadFailed);
    }
}