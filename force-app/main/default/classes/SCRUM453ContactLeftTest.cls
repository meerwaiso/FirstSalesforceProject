/**
 * [SCRUM-453] Functional tests of the Austritt mark (AC-1, AC-2, AC-3, AC-5,
 * AC-7, AC-8, AC-9).
 *
 * House shape (model SCRUM442SatisfactionTest / SCRUM424FirstResponseFlsTest,
 * enforced by scripts/fls-gate.py): every read and write of a new field happens
 * INSIDE System.runAs of an in-test Standard User who holds the SCRUM453
 * Permission Sets. A test that touches a new field as the executing user passes
 * in Test-Org and fails the Prod-Org drift gate, because the field exists in
 * Prod only after release and its assignment is a record, not metadata.
 *
 *   setup   -> User + PermissionSetAssignment inserts FIRST (a User cannot
 *              grant himself an assignment after his own DML: MIXED_DML),
 *              then the record DML inside runAs.
 *   grants  -> Read (all new fields readable), Set (mark editable),
 *              System (the trigger's update of the Account aggregates).
 *              NOT Undo — this class never clears a mark.
 *
 * AC -> method:
 *   AC-1  mark + record intact ................ mark_setsDateDefault_consentUntouched
 *   AC-2  date defaults to the day, correctable mark_setsDateDefault + dateCorrectableLater
 *   AC-3  history stays reachable ............. historyStaysReachable_afterMarking
 *   AC-5  consent untouched by the mark ....... asserted in AC-1/AC-3/AC-9 methods
 *   AC-4  derived display ..................... asserted in AC-1
 *   AC-7  visible on the Case (functional) .... historyStaysReachable_afterMarking
 *   AC-8  aggregates for the overview ......... partialMark / allMarked / bulk / reParenting
 *   AC-9  nothing automatic ................... nothingAutomatic_noSideEffects
 *   AC-6  undo gate ........................... SCRUM453ContactLeftFlsTest (the security half)
 *
 * Fixtures are NON-ZERO on the AC-8 criterion: allMarked_customerWithoutContactPerson
 * and bulk_marking_staysWithinLimits leave Accounts with Contacts_Without_Mark__c = 0
 * and Contacts_Left_Count__c > 0, i.e. the overview matches at least one row.
 */
@isTest
private class SCRUM453ContactLeftTest {

    private static final String MARKED = 'Austritt - not there any more';
    private static final Date PAST_CONSENT = Date.today().addMonths(-6);
    private static final Date LEFT_WHEN = Date.today().addMonths(-3);

    private static final String PS_READ = 'SCRUM453_ContactLeft_Read';
    private static final String PS_SET = 'SCRUM453_ContactLeft_Set';
    private static final String PS_SYSTEM = 'SCRUM453_ContactLeft_System';

    /** In-test Standard User holding Read + Set + System, never Undo. */
    private static User prepareMarker(String tag) {
        Profile p = [SELECT Id, Name FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'SCRUM453 ' + tag,
            Alias             = tag,
            Email             = tag + '@example.invalid',
            Username          = tag + '_' + String.valueOf(System.now().getTime()) + '@example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'Europe/Berlin'
        );
        insert u;
        // SCRUM359_NewsletterConsent is not part of this story: the fixture
        // Contact carries newsletter consent, and those two fields are custom
        // fields of SCRUM-359 — without their PS the runAs user cannot even
        // insert the Contact ("fields being inaccessible on Sobject Contact").
        // House precedent: SCRUM442SatisfactionTest grants SCRUM434_Ursache.
        for (String psName : new List<String>{ PS_READ, PS_SET, PS_SYSTEM,
                                               'SCRUM359_NewsletterConsent' }) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    private static Id newAccount(String tag) {
        Account a = new Account(Name = 'V453 ' + tag);
        insert a;
        return a.Id;
    }

    /** A Contact that once gave newsletter consent — AC-5 must never touch that. */
    private static Id newContact(String tag, Id accId) {
        Contact c = new Contact(LastName = tag,
                                AccountId = accId,
                                NewsletterConsent__c = true, ConsentDate__c = PAST_CONSENT);
        insert c;
        return c.Id;
    }

    private static Contact contact(Id id) {
        List<Contact> l = [SELECT Id, Has_Left_Company__c, Left_Company_Date__c,
                                  Contact_Status_Anzeige__c, NewsletterConsent__c, ConsentDate__c
                           FROM Contact WHERE Id = :id LIMIT 1];
        return l.isEmpty() ? null : l[0];
    }

    /** History fixtures of AC-3 come in via @TestSetup, in System context:
     * Account is a setup object and may not share a transaction with the User +
     * PermissionSetAssignment inserts of the test body (MIXED_DML_OPERATION,
     * house lesson SCRUM-449 — green under RunSpecifiedTests, red under
     * RunLocalTests/CI), and a Case insert inside System.runAs trips the Case
     * triggers, which read custom Case fields this user has no FLS for
     * ("fields being inaccessible on Sobject Case"). The SCRUM-453 fields
     * themselves are still only read and written inside the runAs block. */
    @TestSetup
    static void seedHistory() {
        Account a = new Account(Name = 'V453 history');
        insert a;
        Contact c = new Contact(LastName = 'AC3 seed', AccountId = a.Id,
                                NewsletterConsent__c = true, ConsentDate__c = PAST_CONSENT);
        insert c;
        Case cs = new Case(Status = 'Open', Subject = 'V453 old case',
                           AccountId = a.Id, ContactId = c.Id);
        insert cs;
        Opportunity o = new Opportunity(Name = 'V453 old opp', StageName = 'Closed',
                                        AccountId = a.Id, CloseDate = Date.today().addMonths(-3));
        insert o;
        Task t = new Task(Subject = 'V453 old task', WhoId = c.Id);
        insert t;
    }

    /** @TestSetup statics are not visible from helpers (house SCRUM-449):
     * look the fixture up by a stable field and cache it. */
    private static Id histAcc;
    private static Id histCon;
    private static Id histCase;

    private static Id historyAccount() {
        if (histAcc == null) {
            histAcc = [SELECT Id FROM Account WHERE Name = 'V453 history' LIMIT 1].Id;
        }
        return histAcc;
    }

    private static Id historyContact() {
        if (histCon == null) {
            histCon = [SELECT Id FROM Contact WHERE Name = 'AC3 seed' LIMIT 1].Id;
        }
        return histCon;
    }

    private static Id historyCase() {
        if (histCase == null) {
            histCase = [SELECT Id FROM Case WHERE Subject = 'V453 old case' LIMIT 1].Id;
        }
        return histCase;
    }

    private static Account aggregates(Id accId) {
        List<Account> l = [SELECT Id, Contacts_Without_Mark__c, Contacts_Left_Count__c,
                                  Last_Contact_Left_Date__c
                           FROM Account WHERE Id = :accId LIMIT 1];
        return l.isEmpty() ? null : l[0];
    }

    /* Precondition: the runAs user can see the Contact object at all. Without
     * this, every DML assert below would be green for the wrong reason. */
    @isTest
    static void precondition_contactAccessible() {
        User u = prepareMarker('pre453');
        Boolean readable = false;
        System.runAs(u) {
            readable = Contact.SObjectType.getDescribe().isAccessible();
        }
        System.assert(readable,
            'Precondition failed: the runAs user has no Contact access — every DML '
            + 'assert below would be green for the wrong reason.');
    }

    // ---------- AC-1 + AC-2 + AC-4 + AC-5 ----------
    @isTest
    static void mark_setsDateDefault_consentUntouched() {
        User u = prepareMarker('ac1');
        System.runAs(u) {
            Id accId = newAccount('Mark');
            Id cId = newContact('AC1', accId);

            Contact rec = contact(cId);
            System.assertEquals(true, rec.NewsletterConsent__c, 'fixture: consent set');
            System.assertEquals(PAST_CONSENT, rec.ConsentDate__c, 'fixture: consent date set');
            System.assertEquals('Active', rec.Contact_Status_Anzeige__c, 'AC-4: unmarked reads Active');

            rec.Has_Left_Company__c = true;
            update rec;

            Contact after = contact(cId);
            System.assert(after != null, 'AC-1: the Contact record is still there (never deleted)');
            System.assertEquals(true, after.Has_Left_Company__c, 'AC-1: the mark is set');
            System.assertEquals(Date.today(), after.Left_Company_Date__c,
                'AC-2: no date given -> the day of marking is used');
            System.assertEquals(MARKED, after.Contact_Status_Anzeige__c, 'AC-4: the display follows the mark');
            System.assertEquals(true, after.NewsletterConsent__c,
                'AC-5: the consent itself was NOT changed');
            System.assertEquals(PAST_CONSENT, after.ConsentDate__c,
                'AC-5: the consent date was NOT cleared or changed');

            Account acc = aggregates(accId);
            System.assertEquals(Decimal.valueOf(1), acc.Contacts_Left_Count__c, 'AC-8: one marked');
            System.assertEquals(Decimal.valueOf(0), acc.Contacts_Without_Mark__c, 'AC-8: none left unmarked');
            System.assertEquals(Date.today(), acc.Last_Contact_Left_Date__c, 'AC-8: the leaving date');
        }
    }

    // ---------- AC-2: an exact date is kept, and correctable later ----------
    @isTest
    static void dateCorrectableLater() {
        User u = prepareMarker('ac2');
        System.runAs(u) {
            Id accId = newAccount('DateFix');
            Id cId = newContact('AC2', accId);

            Contact rec = contact(cId);
            rec.Has_Left_Company__c = true;
            rec.Left_Company_Date__c = LEFT_WHEN;
            update rec;
            Contact kept = contact(cId);
            System.assertEquals(LEFT_WHEN, kept.Left_Company_Date__c,
                'AC-2: an exact date given by the user is kept, not overwritten by today');

            kept.Left_Company_Date__c = LEFT_WHEN.addMonths(-1);
            update kept;
            Contact fixed = contact(cId);
            System.assertEquals(LEFT_WHEN.addMonths(-1), fixed.Left_Company_Date__c,
                'AC-2: the date is correctable later');
            System.assertEquals(LEFT_WHEN.addMonths(-1), aggregates(accId).Last_Contact_Left_Date__c,
                'AC-8: the Account aggregate follows the corrected date');
        }
    }

    // ---------- AC-8 partial: a customer with SOME contacts left ----------
    @isTest
    static void partialMark_customerStillHasContacts() {
        User u = prepareMarker('ac4p');
        System.runAs(u) {
            Id accId = newAccount('Partial');
            Id c1 = newContact('P1', accId);
            Id c2 = newContact('P2', accId);
            Id c3 = newContact('P3', accId);

            Contact rec = contact(c1);
            rec.Has_Left_Company__c = true;
            rec.Left_Company_Date__c = LEFT_WHEN;
            update rec;

            Account acc = aggregates(accId);
            System.assertEquals(Decimal.valueOf(1), acc.Contacts_Left_Count__c, 'AC-8: 1 marked');
            System.assertEquals(Decimal.valueOf(2), acc.Contacts_Without_Mark__c,
                'AC-8: 2 still there -> this customer is NOT in the overview');
            System.assertEquals(LEFT_WHEN, acc.Last_Contact_Left_Date__c, 'AC-8: the date');
        }
    }

    // ---------- AC-8 exact: the overview row (NON-ZERO fixture) ----------
    @isTest
    static void allMarked_customerWithoutContactPerson() {
        User u = prepareMarker('ac4a');
        System.runAs(u) {
            Id accId = newAccount('AllLeft');
            Id c1 = newContact('A1', accId);
            Id c2 = newContact('A2', accId);
            Id c3 = newContact('A3', accId);

            List<Contact> marked = new List<Contact>{ contact(c1), contact(c2), contact(c3) };
            for (Integer i = 0; i < marked.size(); i++) {
                marked[i].Has_Left_Company__c = true;
                marked[i].Left_Company_Date__c = LEFT_WHEN.addMonths(i);
            }
            update marked;

            Account acc = aggregates(accId);
            System.assertEquals(Decimal.valueOf(3), acc.Contacts_Left_Count__c, 'AC-8: all 3 marked');
            System.assertEquals(Decimal.valueOf(0), acc.Contacts_Without_Mark__c,
                'AC-8: filter row (Contacts_Without_Mark__c = 0 AND Contacts_Left_Count__c > 0)');
            System.assertEquals(LEFT_WHEN.addMonths(2), acc.Last_Contact_Left_Date__c,
                'AC-8: the NEWEST leaving date, oldest-first sorting basis');
        }
    }

    // ---------- AC-3 + AC-7: history stays reachable, Case shows the mark ----------
    @isTest
    static void historyStaysReachable_afterMarking() {
        Id accId = historyAccount();
        Id cId = historyContact();
        Id csId = historyCase();

        User u = prepareMarker('ac3');
        System.runAs(u) {
            Contact rec = contact(cId);
            rec.Has_Left_Company__c = true;
            rec.Left_Company_Date__c = LEFT_WHEN;
            update rec;

            System.assertEquals(1, [SELECT COUNT() FROM Case WHERE AccountId = :accId],
                'AC-3: the old Case is still reachable');
            System.assertEquals(1, [SELECT COUNT() FROM Opportunity WHERE AccountId = :accId],
                'AC-3: the old Opportunity is still reachable');
            System.assertEquals(1, [SELECT COUNT() FROM Task WHERE WhoId = :cId],
                'AC-3: the activity participant is still reachable');
            List<Case> cases = [SELECT Id, Subject, ContactId, AccountId, Contact_Left_Anzeige__c
                                FROM Case WHERE Id = :csId LIMIT 1];
            System.assertEquals(1, cases.size(), 'AC-3: the Case is still there');
            Case after = cases[0];
            System.assertEquals('V453 old case', after.Subject, 'AC-3: the history was not altered');
            System.assertEquals(cId, after.ContactId, 'AC-3: the Case still points at the Contact');
            System.assert(after.Contact_Left_Anzeige__c != null
                          && after.Contact_Left_Anzeige__c.length() > 0,
                'AC-7: the Case shows the Austritt without opening the Contact');
            System.assertEquals(true, after.Contact_Left_Anzeige__c.startsWith(MARKED),
                'AC-7: the indicator names the mark');
        }
    }

    // ---------- AC-9: nothing automatic ----------
    @isTest
    static void nothingAutomatic_noSideEffects() {
        User u = prepareMarker('ac9');
        System.runAs(u) {
            Id accId = newAccount('Silent');
            Id cId = newContact('AC9', accId);

            Contact rec = contact(cId);
            rec.Has_Left_Company__c = true;
            update rec;

            List<Task> ts = [SELECT Id, Subject FROM Task WHERE AccountId = :accId OR WhoId = :cId];
            System.assertEquals(0, ts.size(),
                'AC-9: marking created no Task, no reminder, no email');
            Contact after = contact(cId);
            System.assertEquals(true, after.Has_Left_Company__c, 'AC-9 sanity: the mark itself applied');
            System.assertEquals(PAST_CONSENT, after.ConsentDate__c,
                'AC-9: not even the consent date was touched');
        }
    }

    // ---------- AC-8 bulk + governor limits ----------
    @isTest
    static void bulk_marking_staysWithinLimits() {
        User u = prepareMarker('bulk');
        System.runAs(u) {
            List<Account> accs = new List<Account>();
            for (Integer i = 0; i < 10; i++) {
                accs.add(new Account(Name = 'V453 bulk ' + i));
            }
            insert accs;

            List<Contact> seeds = new List<Contact>();
            for (Account a : accs) {
                for (Integer j = 0; j < 20; j++) {
                    seeds.add(new Contact(LastName = 'bulk-' + j,
                                          AccountId = a.Id, Has_Left_Company__c = true));
                }
            }
            // ONE bulk insert = ONE trigger invocation (two inserts would be two).
            insert seeds;

            Set<String> names = new Set<String>{'V453 bulk 0', 'V453 bulk 1', 'V453 bulk 2',
                                                'V453 bulk 3', 'V453 bulk 4', 'V453 bulk 5',
                                                'V453 bulk 6', 'V453 bulk 7', 'V453 bulk 8',
                                                'V453 bulk 9'};
            Integer rows = 0;
            for (Account a : [SELECT Id, Contacts_Without_Mark__c, Contacts_Left_Count__c,
                                     Last_Contact_Left_Date__c
                              FROM Account WHERE Name IN :names]) {
                System.assertEquals(Decimal.valueOf(20), a.Contacts_Left_Count__c, 'AC-8 bulk: all marked');
                System.assertEquals(Decimal.valueOf(0), a.Contacts_Without_Mark__c, 'AC-8 bulk: overview row');
                System.assertEquals(Date.today(), a.Last_Contact_Left_Date__c, 'AC-8 bulk: default date');
                rows++;
            }
            System.assertEquals(10, rows, 'AC-8 bulk: 10 overview rows, non-zero');
        }
    }

    // ---------- ADR-4: re-parenting heals old AND new Account ----------
    @isTest
    static void reParenting_healsBothAccounts() {
        User u = prepareMarker('repar');
        System.runAs(u) {
            Id fromId = newAccount('From');
            Id toId = newAccount('To');
            Id cId = newContact('Moved', fromId);

            Contact rec = contact(cId);
            rec.Has_Left_Company__c = true;
            rec.Left_Company_Date__c = LEFT_WHEN;
            update rec;
            System.assertEquals(Decimal.valueOf(1), aggregates(fromId).Contacts_Left_Count__c,
                'before move: From holds the marked contact');

            Contact moved = contact(cId);
            moved.AccountId = toId;
            update moved;

            Account fromAcc = aggregates(fromId);
            Account to = aggregates(toId);
            System.assertEquals(Decimal.valueOf(0), fromAcc.Contacts_Left_Count__c, 'ADR-4: old Account healed');
            System.assert(fromAcc.Last_Contact_Left_Date__c == null, 'ADR-4: old Account date cleared');
            System.assertEquals(Decimal.valueOf(1), to.Contacts_Left_Count__c, 'ADR-4: new Account counted');
            System.assertEquals(Decimal.valueOf(0), to.Contacts_Without_Mark__c, 'ADR-4: new Account is an overview row');
            System.assertEquals(LEFT_WHEN, to.Last_Contact_Left_Date__c, 'ADR-4: date carried over');
        }
    }

    // ---------- idempotence of the full recompute ----------
    @isTest
    static void recompute_isIdempotent() {
        User u = prepareMarker('idem');
        System.runAs(u) {
            Id accId = newAccount('Idem');
            Id cId = newContact('I1', accId);
            Contact rec = contact(cId);
            rec.Has_Left_Company__c = true;
            update rec;

            Account first = aggregates(accId);
            Integer soqlBefore = SCRUM453ContactLeftHandler.recomputeSoqlCount;
            SCRUM453ContactLeftHandler.recompute(new Set<Id>{ accId });
            Account second = aggregates(accId);
            Integer soqlAfter = SCRUM453ContactLeftHandler.recomputeSoqlCount;

            System.assertEquals(first.Contacts_Left_Count__c, second.Contacts_Left_Count__c, 'idempotent: count stable');
            System.assertEquals(first.Contacts_Without_Mark__c, second.Contacts_Without_Mark__c, 'idempotent: unmarked stable');
            System.assertEquals(first.Last_Contact_Left_Date__c, second.Last_Contact_Left_Date__c, 'idempotent: date stable');
            System.assertEquals(2, soqlAfter - soqlBefore,
                'one recompute call = 2 aggregate SOQL, independent of the batch');
        }
    }

    // ---------- AC-6 is NOT tested here, deliberately ----------
    // The undo gate depends on the RUNNING user, and both real users of this org
    // (CLI target-org user + the human test account) are the two SCRUM428_Teamleitung
    // holders, i.e. they hold SCRUM453_ContactLeft_Undo. A negative undo test under
    // them is unsatisfiable by construction (a Permission Set can only grant, never
    // revoke). AC-6 negative + positive live in SCRUM453ContactLeftFlsTest, which
    // builds its own runAs users with an explicit PS set — house SCRUM445/442 shape.

    // ---------- trigger branch: after delete heals the aggregates ----------
    @isTest
    static void deleteHealsAggregates() {
        User u = prepareMarker('dele');
        System.runAs(u) {
            Id accId = newAccount('Delete');
            Id c1 = newContact('D1', accId);
            Id c2 = newContact('D2', accId);
            Contact m = contact(c2);
            m.Has_Left_Company__c = true;
            m.Left_Company_Date__c = LEFT_WHEN;
            update m;
            System.assertEquals(Decimal.valueOf(1), aggregates(accId).Contacts_Left_Count__c,
                'before delete: one marked');

            delete contact(c2);
            Account acc = aggregates(accId);
            System.assertEquals(Decimal.valueOf(0), acc.Contacts_Left_Count__c,
                'AC-8: a deleted contact is no longer counted');
            System.assertEquals(Decimal.valueOf(1), acc.Contacts_Without_Mark__c,
                'AC-8: the remaining contact keeps the customer out of the overview');
            System.assert(acc.Last_Contact_Left_Date__c == null,
                'AC-8: no leaving date is left behind');
        }
    }

    // ---------- SCRUM-517 T2 (P3): lead conversion WITHOUT any 453 grant ----------
    /**
     * Measured defect (516-Review drift-gate log: SCRUM410CustomerTransferTest
     * x2 at ContactLeftGuardTrigger AfterInsert; SCRUM516LeadScoreTest
     * convert_clearsScore needed an admin savepoint): the after-insert recompute
     * SELECTed Account/Contact custom fields in user mode -> "No such column"
     * -> CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY killed lead conversion for every
     * user without the 453 PS. Fix: recompute in SYSTEM_MODE (house 506) +
     * trigger try/catch. This test converts a Lead as a Standard User with NO
     * permission sets at all. House order: setup DML (User) strictly first,
     * business DML inside runAs. The aggregate read-back happens AFTER the
     * runAs block on purpose — the bare user cannot even SELECT those fields
     * (that is the wall this ticket removes from the WRITE path).
     */
    @isTest
    static void scrum517_convertWithout453Ps_succeeds() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'SCRUM517 Bare',
            Alias             = 's517bare',
            Email             = 's517bare@example.invalid',
            Username          = 's517bare_' + String.valueOf(System.now().getTime()) + '@example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'America/Los_Angeles'
        );
        insert u; // setup DML first (MIXED_DML, house SCRUM-449)
        // The Lead is seeded in admin context; ONLY the conversion runs under the
        // bare user — that is the exact path the defect killed.
        Lead l = new Lead(Company = 'V517 Konvertierung', LastName = 'OhnePS');
        insert l;

        Database.LeadConvertResult res;
        System.runAs(u) {
            Test.startTest();
            Database.LeadConvert lc = new Database.LeadConvert();
            lc.setLeadId(l.Id);
            lc.setConvertedStatus('Closed - Converted');
            res = Database.convertLead(lc);
            Test.stopTest();
        }
        System.assert(res.isSuccess(),
            'SCRUM-517 P3: conversion must save for a user without any 453 PS: ' + res.getErrors());
        System.assertNotEquals(null, res.getAccountId(), 'SCRUM-517 P3: conversion created its Account');

        // Has_Left_Company__c defaults to false -> the converted contact is
        // "still there": the SYSTEM_MODE recompute healed the aggregates
        // synchronously during the conversion, no 453 PS involved.
        Account a = aggregates(res.getAccountId());
        System.assertEquals(Decimal.valueOf(1), a.Contacts_Without_Mark__c,
            'SCRUM-517 P3: unmarked aggregate written synchronously without PS');
        System.assertEquals(Decimal.valueOf(0), a.Contacts_Left_Count__c,
            'SCRUM-517 P3: left aggregate correct without PS');
    }

    // ---------- SCRUM-517 T3 (P3): nightly reconcile heals stale aggregates ----------
    /**
     * ADR-3 Schritt 4: full recompute of every Account with Contact activity,
     * chunked à 200, admin context. Chunk processing follows structurally from
     * the batch size (fixtures < 200 = one chunk); what this test proves is the
     * Vollbestand run: corrupted aggregates (simulated drift) are healed by the
     * scheduler-launched batch. Idempotence (second run = 0 writes) is the
     * handler's own write-only-on-change contract, already covered by
     * recompute_isIdempotent.
     */
    @isTest
    static void scrum517_reconcileScheduler_healsStaleAggregates() {
        Account a = new Account(Name = 'V517 Reconcile');
        insert a;
        Contact c = new Contact(LastName = 'RC', AccountId = a.Id,
                                Has_Left_Company__c = true, Left_Company_Date__c = LEFT_WHEN);
        insert c; // the trigger already healed to 1/0/date synchronously
        // simulate drift: corrupt the aggregates directly (admin DML)
        Account stale = new Account(Id = a.Id,
                                    Contacts_Without_Mark__c = Decimal.valueOf(99),
                                    Contacts_Left_Count__c = Decimal.valueOf(0),
                                    Last_Contact_Left_Date__c = null);
        update stale;
        System.assertEquals(Decimal.valueOf(99), aggregates(a.Id).Contacts_Without_Mark__c,
            'precondition: aggregates are corrupted');

        Test.startTest();
        new SCRUM453ContactLeftReconcileScheduler().execute(null);
        Test.stopTest();

        Account healed = aggregates(a.Id);
        System.assertEquals(Decimal.valueOf(0), healed.Contacts_Without_Mark__c,
            'SCRUM-517 P3: reconcile healed Contacts_Without_Mark__c');
        System.assertEquals(Decimal.valueOf(1), healed.Contacts_Left_Count__c,
            'SCRUM-517 P3: reconcile healed Contacts_Left_Count__c');
        System.assertEquals(LEFT_WHEN, healed.Last_Contact_Left_Date__c,
            'SCRUM-517 P3: reconcile healed Last_Contact_Left_Date__c');
    }
}
