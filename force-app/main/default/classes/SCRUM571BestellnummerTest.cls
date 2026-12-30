/**
 * [SCRUM-571] Developer artefact - AC1..AC6 of the customer order-number model.
 *
 * House shape (SCRUM467OfferExpiryTest): refusal via try { update } catch
 * (DmlException e) plus msg.contains(...) plus record-unchanged assert.
 * User + PermissionSetAssignment are System-context setup DML (house SCRUM-442
 * Cause E: no PSA in the same transaction boundary logic as business DML -
 * setup first, business DML inside System.runAs per fls-gate).
 *
 * AC4 trap (design Sec6.1): a record that is ALREADY Closed Won must not be
 * brought to Won here (that would violate AC1). The honest path: win the deal
 * while the account has NO flag, set the flag afterwards (Account update, no
 * Stage change on the Opportunity), then make the small correction.
 *
 * Stage value is 'Closed Won' - measured in Test-Org 2026-12-30 (B1), NOT 'Won'.
 *
 * @author developer-agent
 * @date 2026-12-30
 */
@isTest
private class SCRUM571BestellnummerTest {

    private static User setupUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Scr571-' + tag,
            Alias = ('571' + tag).left(8),
            Email = 'scr571-' + tag + '@example.invalid',
            Username = 'scr571-' + tag + '-' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;
        // House SCRUM-445/459: the existing OpportunityFollowupMonitorTrigger
        // runs in USER mode and reads/writes its six monitoring fields, so the
        // fixture user needs those grants or any successful Opportunity update
        // dies with "No such column 'Followup_Required__c'" (measured 2026-12-30).
        List<String> psNames = new List<String>{
            'SCRUM571_Bestellnummer',
            'SCRUM459_FollowupMonitoring_Read',
            'SCRUM459_FollowupMonitoring_Write'
        };
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet WHERE Name IN :psNames]) {
            psa.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id));
        }
        System.assertEquals(psNames.size(), psa.size(),
            'precondition: all fixture Permission Sets are deployed');
        insert psa;
        return u;
    }

    // AC1: flag = Ja, no order number -> closing as Won is refused, nothing changes.
    @isTest
    static void ac1_flagJa_ohneNummer_wonAbgelehnt() {
        User mgr = setupUser('ac1');

        System.runAs(mgr) {
            Account a = new Account(
                Name = 'TEST SCRUM571 AC1 flag account',
                Bestellnummer_Pflicht__c = true
            );
            insert a;

            Opportunity o = new Opportunity(
                Name = 'TEST SCRUM571 AC1 deal',
                AccountId = a.Id,
                StageName = 'Prospecting',
                Amount = 5000.00,
                CloseDate = Date.today().addDays(10)
            );
            insert o;

            Boolean refused = false;
            String msg = '';
            try {
                Opportunity closeAttempt = new Opportunity(
                    Id = o.Id,
                    StageName = 'Closed Won',
                    Amount = 5000.00
                );
                update closeAttempt;
            } catch (DmlException e) {
                refused = true;
                msg = e.getMessage();
            }
            System.assert(refused, 'AC1: closing a flagged account deal as Won MUST be refused');
            System.assert(msg.contains('Bestellnummer'),
                'AC1: the refusal names what is missing - ' + msg);
            System.assert(msg.contains('verlangt'),
                'AC1: the refusal says why - ' + msg);

            Opportunity after = [SELECT Id, StageName, Amount
                                 FROM Opportunity WHERE Id = :o.Id LIMIT 1];
            System.assertEquals('Prospecting', after.StageName,
                'AC1: nothing on the record changed - the stage stays open');
            System.assertEquals(5000.00, after.Amount,
                'AC1: the amount is untouched');
        }
    }

    // AC2: the read-only status field shows the obligation without opening the account.
    @isTest
    static void ac2_statusFeld_zeigtPflicht() {
        User mgr = setupUser('ac2');

        System.runAs(mgr) {
            Account aFlag = new Account(
                Name = 'TEST SCRUM571 AC2 flagged',
                Bestellnummer_Pflicht__c = true
            );
            Account aPlain = new Account(Name = 'TEST SCRUM571 AC2 unflagged');
            insert new Account[] { aFlag, aPlain };

            Opportunity oFlag = new Opportunity(
                Name = 'TEST SCRUM571 AC2 flagged deal',
                AccountId = aFlag.Id,
                StageName = 'Prospecting',
                Amount = 1000.00,
                CloseDate = Date.today().addDays(5)
            );
            Opportunity oPlain = new Opportunity(
                Name = 'TEST SCRUM571 AC2 plain deal',
                AccountId = aPlain.Id,
                StageName = 'Prospecting',
                Amount = 1000.00,
                CloseDate = Date.today().addDays(5)
            );
            insert new Opportunity[] { oFlag, oPlain };

            Opportunity f1 = [SELECT Bestellnummer_Status__c FROM Opportunity
                              WHERE Id = :oFlag.Id LIMIT 1];
            System.assertEquals('Bestellnummer ZWINGEND - fehlt', f1.Bestellnummer_Status__c,
                'AC2: flagged account without number shows the obligation');

            Opportunity p1 = [SELECT Bestellnummer_Status__c FROM Opportunity
                              WHERE Id = :oPlain.Id LIMIT 1];
            // Measured 2026-12-30: a Text formula returning "" reads back as null.
            System.assert(String.isBlank(p1.Bestellnummer_Status__c),
                'AC2: unflagged account shows nothing, got: ' + p1.Bestellnummer_Status__c);

            Opportunity fill = new Opportunity(
                Id = oFlag.Id,
                Bestellnummer_Kunde__c = 'BN-2026-004711'
            );
            update fill;

            Opportunity f2 = [SELECT Bestellnummer_Status__c FROM Opportunity
                              WHERE Id = :oFlag.Id LIMIT 1];
            System.assertEquals('Bestellnummer erfasst', f2.Bestellnummer_Status__c,
                'AC2: after entering the number the status flips to recorded');
        }
    }

    // AC3: account without flag -> Won without number, no check, no behaviour change.
    @isTest
    static void ac3_ohneFlag_wonOhnePruefung() {
        User mgr = setupUser('ac3');

        System.runAs(mgr) {
            Account a = new Account(Name = 'TEST SCRUM571 AC3 unflagged');
            insert a;
            Opportunity o = new Opportunity(
                Name = 'TEST SCRUM571 AC3 deal',
                AccountId = a.Id,
                StageName = 'Prospecting',
                Amount = 250.00,
                CloseDate = Date.today().addDays(3)
            );
            insert o;

            Opportunity closeAttempt = new Opportunity(
                Id = o.Id,
                StageName = 'Closed Won',
                Amount = 250.00
            );
            update closeAttempt; // must not throw

            Opportunity after = [SELECT StageName FROM Opportunity WHERE Id = :o.Id LIMIT 1];
            System.assertEquals('Closed Won', after.StageName,
                'AC3: an unflagged account deal closes as Won without any check');
        }
    }

    // AC4: already-won deal survives a small later correction without the number.
    // Honest path (design Sec6.1): win WITHOUT the flag, set the flag afterwards,
    // then correct the deal - the VR must not fire because StageName is unchanged.
    @isTest
    static void ac4_bereitsWon_korrekturOhneNummer_geht() {
        User mgr = setupUser('ac4');

        System.runAs(mgr) {
            Account a = new Account(Name = 'TEST SCRUM571 AC4 account');
            insert a;
            Opportunity o = new Opportunity(
                Name = 'TEST SCRUM571 AC4 deal',
                AccountId = a.Id,
                StageName = 'Prospecting',
                Amount = 900.00,
                CloseDate = Date.today().addDays(7)
            );
            insert o;

            // Won while unflagged - allowed (AC3 path), number stays empty.
            Opportunity won = new Opportunity(
                Id = o.Id,
                StageName = 'Closed Won',
                Amount = 900.00
            );
            update won;

            // Flag set AFTER the win - Account update, no Stage change on the deal.
            Account flagNow = new Account(
                Id = a.Id,
                Bestellnummer_Pflicht__c = true
            );
            update flagNow;

            // Small correction on the already-won deal - must go through (AC4).
            Opportunity fix = new Opportunity(
                Id = o.Id,
                Amount = 950.00
            );
            update fix; // must not throw

            Opportunity after = [SELECT StageName, Amount FROM Opportunity
                                 WHERE Id = :o.Id LIMIT 1];
            System.assertEquals('Closed Won', after.StageName,
                'AC4: the deal stays won');
            System.assertEquals(950.00, after.Amount,
                'AC4: the correction is saved without an order number');
        }
    }

    // AC5: the accounting list predicate finds open flagged deals without number.
    @isTest
    static void ac5_offeneFlagChance_inListe() {
        User mgr = setupUser('ac5');

        System.runAs(mgr) {
            Account a = new Account(
                Name = 'TEST SCRUM571 AC5 flagged',
                Bestellnummer_Pflicht__c = true
            );
            insert a;

            Opportunity openNoNumber = new Opportunity(
                Name = 'TEST SCRUM571 AC5 open without number',
                AccountId = a.Id,
                StageName = 'Prospecting',
                Amount = 300.00,
                CloseDate = Date.today().addDays(14)
            );
            Opportunity openWithNumber = new Opportunity(
                Name = 'TEST SCRUM571 AC5 open WITH number',
                AccountId = a.Id,
                StageName = 'Proposal',
                Amount = 400.00,
                CloseDate = Date.today().addDays(21),
                Bestellnummer_Kunde__c = 'BN-AC5-1'
            );
            insert new Opportunity[] { openNoNumber, openWithNumber };

            List<Opportunity> listed = [
                SELECT Id FROM Opportunity
                WHERE Account.Bestellnummer_Pflicht__c = true
                  AND IsClosed = false
                  AND Bestellnummer_Kunde__c = null
            ];
            Set<Id> ids = new Set<Id>();
            for (Opportunity row : listed) { ids.add(row.Id); }
            System.assert(ids.contains(openNoNumber.Id),
                'AC5: the open flagged deal without number IS in the list');
            System.assert(!ids.contains(openWithNumber.Id),
                'AC5: the deal WITH a number is NOT in the list');
        }
    }

    // AC6: a new account without an explicit value defaults the flag to false.
    @isTest
    static void ac6_bestandskunden_flagDefaultFalse() {
        User mgr = setupUser('ac6');

        System.runAs(mgr) {
            Account a = new Account(Name = 'TEST SCRUM571 AC6 fresh customer');
            insert a;
            Account after = [SELECT Bestellnummer_Pflicht__c FROM Account
                             WHERE Id = :a.Id LIMIT 1];
            System.assertEquals(false, after.Bestellnummer_Pflicht__c,
                'AC6: the flag defaults to false - no backfill for existing customers');
        }
    }
}
