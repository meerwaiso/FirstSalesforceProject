/**
 * [SCRUM-547] Notify-Tests: die reinen Service-Textbausteine (exakte deutsche
 * Ausgabe), die Matching-Semantik (resolveTargetOwner — Länder-first,
 * längster Präfix, kein Match) und der Versandpfad sendForOwners.
 *
 * House: CampaignOverBudgetNotifier (buildMessage/Bodies REIN und
 * SOQL-frei) + SCRUM428CaseConfirmation. Messaging.sendEmail versendet im
 * Test-Kontext nicht — beobachtbar ist der Rückgabewert von sendForOwners
 * (Anzahl gebauter/gesendeter Mails) plus das Debug-Verhalten nicht;
 * Deliverability ist nicht als EmailMessage-Zeile messbar (Hausbefund).
 *
 * Fixture-User/PSA im @testSetup (eigene Transaktion, MIXED-DML-Hauslehre);
 * Business-DML unter runAs(mgr) mit 547-PSen + 442-Object-Access.
 *
 * @author developer-agent
 * @date 2026-12-20
 */
@isTest
private class SCRUM547RealignmentNotifyTest {

    private static final String[] BASE_PS = new String[] {
        'SCRUM442_TestObjectAccess'
    };

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String ts = String.valueOf(DateTime.now().getTime());
        // Index 0 = mgr, 1 = repOld, 2 = repNew, 3 = dep.
        List<User> users = new List<User>();
        users.add(mkUser(p, 'Mgr', ts, 's547nmg'));
        users.add(mkUser(p, 'RepOld', ts, 's547nol'));
        users.add(mkUser(p, 'RepNew', ts, 's547nne'));
        users.add(mkUser(p, 'Dep', ts, 's547ndp'));
        insert users;

        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet]) {
            psIds.put(ps.Name, ps.Id);
        }
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (Integer i = 0; i < users.size(); i++) {
            List<String> names = new List<String>(BASE_PS);
            if (i == 0) {
                names.add('SCRUM547_Realignment_Manager');
                names.add('SCRUM547_Realignment_Write');
            }
            for (String n : names) {
                psa.add(new PermissionSetAssignment(
                    AssigneeId = users[i].Id, PermissionSetId = psIds.get(n)));
            }
        }
        insert psa;
    }

    private static User mkUser(Profile p, String role, String ts, String alias) {
        return new User(ProfileId = p.Id, LastName = 'Scr547N' + role, Alias = alias,
            Email = 'scr547n_' + role.toLowerCase() + '_' + ts + '@example.invalid',
            Username = 'scr547n_' + role.toLowerCase() + '_' + ts + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles');
    }

    private static User fixtureUser(String role) {
        return [SELECT Id FROM User
                WHERE LastName = :('Scr547N' + role) LIMIT 1];
    }

    // ---- N1: Service-Textbausteine — exakte Ausgabe, rein ----------------
    @isTest
    static void serviceTextBuilders_exactGermanOutput() {
        System.assertEquals(
            'Regionsumplanung REALIGNMENT-0001: Kunden, die Sie abgeben',
            RealignmentService.lossSubject('REALIGNMENT-0001'),
            'N1: loss subject carries the plan number.');
        System.assertEquals(
            'Regionsumplanung REALIGNMENT-0001: Kunden, die Sie erhalten',
            RealignmentService.gainSubject('REALIGNMENT-0001'),
            'N1: gain subject carries the plan number.');

        System.assertEquals('Deal A (5000 €)',
            RealignmentService.buildDealLine('Deal A', 5000),
            'N1: deal line with amount.');
        System.assertEquals('Deal B (0 €)',
            RealignmentService.buildDealLine('Deal B', null),
            'N1: null amount counts as 0.');

        System.assertEquals('Kunde X — offene Deals: keine offenen Deals',
            RealignmentService.buildCustomerLine('Kunde X', null),
            'N1: no open deals -> literal marker.');
        System.assertEquals('Kunde X — offene Deals: keine offenen Deals',
            RealignmentService.buildCustomerLine('Kunde X',
                new List<String>()),
            'N1: empty list -> same marker.');

        String twoDeals = RealignmentService.buildCustomerLine('Kunde X',
            new List<String>{
                RealignmentService.buildDealLine('Deal A', 5000),
                RealignmentService.buildDealLine('Deal B', 2500) });
        System.assertEquals('Kunde X — offene Deals: Deal A (5000 €), Deal B (2500 €)',
            twoDeals, 'N1: deals joined with comma.');

        String body = RealignmentService.buildListBody('REALIGNMENT-0001',
            'Die folgenden Kunden geben Sie ab:',
            new List<String>{twoDeals});
        System.assert(body.contains('Die folgenden Kunden geben Sie ab:'),
            'N1: headline in body.');
        System.assert(body.contains('• Kunde X — offene Deals:'),
            'N1: bullet line in body.');
        System.assert(body.contains('REALIGNMENT-0001'),
            'N1: plan name in body (traceability pointer).');
        // Leer-Platzhalter nur bei LEERER Liste:
        String emptyBody = RealignmentService.buildListBody('REALIGNMENT-0002',
            'Headline', null);
        System.assert(emptyBody.contains('(keine Einträge)'),
            'N1: empty list -> placeholder, got body: ' + emptyBody);
        System.assert(!body.contains('(keine Einträge)'),
            'N1: a filled list must NOT carry the placeholder.');
    }

    // ---- N2: resolveTargetOwner — Länder-first, längster Präfix, null -----
    @isTest
    static void resolveTargetOwner_countryFirst_thenLongestPrefix() {
        Id north = fixtureUser('RepNew').Id;
        Id south = fixtureUser('Dep').Id;

        // In-memory Zeilen (kein DML): Nord '2' + '21', Süd Land 'France'.
        List<Realignment_Mapping__c> rows = new List<Realignment_Mapping__c>{
            new Realignment_Mapping__c(Region_Name__c = 'Nord',
                Postal_Prefixes__c = '2,21', Target_Owner__c = north),
            new Realignment_Mapping__c(Region_Name__c = 'Sued',
                Countries__c = 'France', Postal_Prefixes__c = '3',
                Target_Owner__c = south) };

        // Länder-first schlägt PLZ: 'France' + PLZ '3xxxx' -> Süd (Land),
        // nicht Nord (Präfix '2' matcht nicht, aber '3' wäre Süd anyway) —
        // sauberer Test: Land 'France' bei PLZ '20097' (würde Nord treffen).
        Account fr = new Account(BillingCountry = 'France',
            BillingPostalCode = '20097');
        System.assertEquals(south, RealignmentService.resolveTargetOwner(fr, rows),
            'N2: country-first beats the postal prefix.');

        // Länder-Match ist trim+upper tolerant.
        Account fr2 = new Account(BillingCountry = ' france ',
            BillingPostalCode = '75001');
        System.assertEquals(south, RealignmentService.resolveTargetOwner(fr2, rows),
            'N2: country match trims and upper-cases.');

        // Längster Präfix gewinnt: '21xxx' -> Nord (Zeile 1, Präfix '21').
        Account a21 = new Account(BillingCountry = 'Germany',
            BillingPostalCode = '21147');
        System.assertEquals(north, RealignmentService.resolveTargetOwner(a21, rows),
            'N2: longest prefix wins (house semantics).');

        // Kein Match -> null (Kunde bleibt, keine Zeile).
        Account none = new Account(BillingCountry = 'Germany',
            BillingPostalCode = '99999');
        System.assertEquals(null, RealignmentService.resolveTargetOwner(none, rows),
            'N2: no match -> null.');

        // Land ohne PLZ und ohne Länder-Treffer -> null.
        Account noPc = new Account(BillingCountry = 'Italy',
            BillingPostalCode = null);
        System.assertEquals(null, RealignmentService.resolveTargetOwner(noPc, rows),
            'N2: unmatched country + no postal -> null.');

        // Leere Zeilenliste -> null.
        System.assertEquals(null,
            RealignmentService.resolveTargetOwner(a21, new List<Realignment_Mapping__c>()),
            'N2: empty mapping -> null.');
    }

    // ---- N3: sendForOwners — Verlust/Gewinn/Stellvertretung ---------------
    @isTest
    static void sendForOwners_lossGainAndDeputyMails() {
        User mgr = fixtureUser('Mgr');
        Id repOld = fixtureUser('RepOld').Id;
        Id repNew = fixtureUser('RepNew').Id;
        Id dep = fixtureUser('Dep').Id;

        Id planId;
        Id accId;
        System.runAs(mgr) {
            SalesRegionRealignment__c plan = new SalesRegionRealignment__c(
                Status__c = 'Entwurf');
            insert plan;
            planId = plan.Id;

            Account acc = new Account(Name = 'Notify Kunde',
                BillingPostalCode = '20097', BillingCountry = 'Germany',
                OwnerId = repOld);
            insert acc;
            accId = acc.Id;
            insert new List<Realignment_Move__c>{
                new Realignment_Move__c(Realignment__c = planId,
                    Account__c = accId, Previous_Owner__c = repOld,
                    Target_Owner__c = repNew, Final_Owner__c = repNew,
                    Status__c = 'Verschoben'),
                new Realignment_Move__c(Realignment__c = planId,
                    Account__c = accId, Previous_Owner__c = repOld,
                    Target_Owner__c = repNew, Final_Owner__c = dep,
                    Deputy__c = dep, Status__c = 'Stellvertretung') };
        }
        // Opportunity TOP-LEVEL (System-Kontext): kein 442/547-PS im
        // NotifyTest-Bundle gewährt Opp-Objektzugriff (gemessen 2026-12-20);
        // Haus 516 deckt Fixture-DML als Test-Runner ab.
        insert new Opportunity(AccountId = accId, Name = 'Offener Deal',
            StageName = 'Prospecting',
            CloseDate = Date.today().addMonths(2), Amount = 5000,
            OwnerId = repOld);

        Test.startTest();
        Integer sent = RealignmentNotify.sendForOwners(planId,
            new List<Id>{repOld, repNew, dep});
        // Enqueue-Pfad im GLEICHEN Fenster (Haus 538/527/436: EINE
        // startTest/stopTest-Pair pro Methode — ein zweites Fenster wirft
        // FinalException "Testing already started", gemessen 2026-12-20).
        RealignmentNotify.enqueueForPlan(planId);
        Test.stopTest();

        // repOld: 1 Verlust-Mail; repNew: 1 Gewinn-Mail (Zeile 1);
        // dep: 1 Gewinn-Mail (Zeile 2 Stellvertretung + Final).
        System.assertEquals(3, sent,
            'N3: one mail per (owner, direction) — loss repOld, gain repNew, '
                + 'gain deputy.');
        // (Die enqueueden NotifyJobs laufen im Test-Kontext deferred bis
        //  stopTest — der Aufruf selbst ist der Nachweis, dass das
        //  Sammel- und Chunk-Segment nicht wirft.)
    }
}