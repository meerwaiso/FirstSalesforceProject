/**
 * [SCRUM-537] Rollup-Korrektheit (T2): won/lost/Amount-Aenderung/Relink
 * aktualisiert die Zahlen BEIDER betroffener Kampagnen; Lead-Aenderungen
 * (einschl. Konvertierung) ebenso. Bulk-Methode holds Governor-Limits.
 *
 * House-Shape (GroupRollupTriggerTest, SCRUM-521): Setup-DML (Test-User +
 * PSA) VOR der Pair, GEN EINE Test.startTest/stopTest-Pair pro Methode
 * (zweites Paar -> FinalException, Haus-Memory).
 *
 * [SCRUM-537 Prod-Fix, 17.12.] Bisher: Business-DML teils unter
 * runAs(admin()), Verifikations-SOQL (requery/bulk-Query) teils AUSSERHALB
 * von runAs. In der Prod-Validate lief beides als Running-User OHNE FLS auf
 * den neuen Feldern (Prod-Run 50139352156: 9 Fehler — 5x "No such column
 * 'Leads_Sourced__c'", 4x "fields being inaccessible on Sobject Lead";
 * Probe 17.12. in Test-Org bestaetigt: User ohne PS -> genau diese Fehler,
 * obwohl die Felder existieren). Jetzt: GESAMTER Testkoerper — Seed,
 * Business-DML UND Verifikation — unter runAs(einem Test-User mit PS):
 * mkRollupUser (381+537, Marketing-Flag) fuer die Rollup-Pfade,
 * mkSalesUser (nur Sales-PS) fuer den T2g-Probe. Auch T2g' Setup laeuft
 * nicht mehr unter admin(): Setup-DML (beide User) zuerst, Seed unter
 * runAs(mkRollupUser), Relink unter runAs(sales), Verifikation unter
 * runAs(mkRollupUser) — der Sales-User hat keine Lese-FLS auf
 * Won_Revenue__c und koennte also selbst nicht verifizieren.
 *
 * Attribution (ADR-5): nur IsWon = true zaehlt als Revenue; lost/open
 * contribute nichts; Lead.Campaign__c zaehlt Leads/Converted.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
@isTest
private class CampaignRollupServiceTest {

    private static Campaign mkCampaign(String tag) {
        return new Campaign(Name = 'V537 ' + tag,
                            StartDate = Date.today().addDays(-30));
    }

    private static Opportunity mkOpp(String name, Id accId, String stage,
                                     Decimal amount, Id campId) {
        Opportunity o = new Opportunity(Name = name, AccountId = accId,
                                        StageName = stage, Amount = amount,
                                        CloseDate = Date.today());
        o.CampaignId = campId;
        if (stage == 'Closed Lost') {
            // SCRUM-381 Validation Rule: Verlustgrund bei Closed Lost
            o.Loss_Reason__c = 'ZuTeuer';
        }
        return o;
    }

    private static Campaign requery(Id campId) {
        return [SELECT Id, Leads_Sourced__c, Converted_Leads__c, Won_Revenue__c
                FROM Campaign WHERE Id = :campId LIMIT 1];
    }

    /** Sales-Proxy fuer den T2g-Probe: NUR das Sales-PS (Campaign-Read +
     * Name — KEINE FLS auf die Rollup-/Kosten-Felder). UserPermissions-
     * MarketingUser=true gemäss User-Anweisung 2026-12-17 Item 3: Test-User,
     * die (mittelbar ueber den async Job) Kampagnen schreiben, brauchen das
     * Object-Flag — es aendert nichts an der FLS-Denial-Lage des Probes.
     *
     * Wichtig (gemessen, Validate 0AfWU00000e1Z4j0AE): der Deal-Change im
     * Probe darf WEDER Amount NOCH IsClosed aendern — das Haus-Trigger-
     * Paar OpportunityFollowupMonitorTrigger/FollowupMonitoringHandler
     * recalculationed bei genau diesen Feldänderungen und queried 6
     * Followup-Felder (Followup_Required__c etc.), auf die der Sales-User
     * keine FLS hat -> CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY. Ein Relink
     * (CampaignId) umgeht den Relevance-Filter und haelt den Probe bei
     * "User NUR mit Sales-PS". */
    private static User mkSalesUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'SysMode537',
            Alias = 's537' + stamp.substring(stamp.length() - 4), // max 8 (gemessen)
            Email = 's537sm_' + stamp + '@example.invalid',
            Username = 's537sm_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true
        );
        insert u; // Setup-DML zuerst (MIXED_DML-Haus-Regel)
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name = 'SCRUM537_Sales_Campaign_Read'
                                  LIMIT 1];
        System.assert(!ps.isEmpty(),
            'precondition: SCRUM537_Sales_Campaign_Read deployed (phase 3)');
        insert new PermissionSetAssignment(
            AssigneeId = u.Id, PermissionSetId = ps[0].Id); // Setup-DML
        return u;
    }

    /** Test-User fuer T2a/T2d (und jetzt ALLE Rollup-Pfade, Prod-Fix):
     * braucht FLS auf Opportunity.Loss_Reason__c (SCRUM381_LeadFollowUp —
     * das CLI-/CI-Running-User-Profil hat sie NICHT, gemessen 17.12.:
     * "No such column" im SOQL + Feld fehlt im Describe) + Campaign-
     * CRUD/FLS (SCRUM537_Marketing_Campaigns) + Marketing-Flag (User-
     * Anweisung Item 3). Zusaetzlich die 459-PS (Read + Write): jede
     * IsClosed- oder Amount-Aenderung auf einer Opportunity feuert den
     * Relevance-Filter von OpportunityFollowupMonitorTrigger, und der
     * Handler laeuft im USER-Kontext — er SOQLt die sechs Followup-Felder
     * (Read) und schreibt sie ggf. zurueck (Write). Gemessen 17.12. in
     * Test-Org: ohne die 459-PS stirbt T2b (Amount-Change) mit
     * "No such column 'Followup_Required__c'" im Trigger; dasselbe Muster
     * macht SCRUM449OpportunityRiskTest.ac7_closedLost_cleared in Prod rot.
     * Test-lokale Zuweisung an den Fixture-User (Haus SCRUM-442) — die
     * freigegebenen 459-PS werden NICHT verbreitert.
     * Setup-DML zuerst (MIXED_DML), der gesamte Testkoerper spaeter unter
     * runAs. */
    private static User mkRollupUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Rollup' + tag,
            Alias = 'r537' + tag,
            Email = 's537r' + tag + '_' + stamp + '@example.invalid',
            Username = 's537r' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true
        );
        insert u; // Setup-DML zuerst (MIXED_DML-Haus-Regel)
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name IN
                                    ('SCRUM381_LeadFollowUp',
                                     'SCRUM537_Marketing_Campaigns',
                                     'SCRUM459_FollowupMonitoring_Read',
                                     'SCRUM459_FollowupMonitoring_Write')];
        System.assertEquals(4, ps.size(),
            'precondition: alle vier PS deployed (381 + 537 + 459 Read/Write)');
        List<PermissionSetAssignment> assigns = new List<PermissionSetAssignment>();
        for (PermissionSet s : ps) {
            assigns.add(new PermissionSetAssignment(
                AssigneeId = u.Id, PermissionSetId = s.Id));
        }
        insert assigns; // Setup-DML
        return u;
    }

    /** T2a: nur won zaehlt als Revenue — lost und open contribute nichts. */
    @isTest
    static void wonLostOpen_countOnlyWonRevenue() {
        Id a, b;
        User ru = mkRollupUser('A'); // Setup-DML VOR dem runAs-Block
        System.runAs(ru) {
            Account acc = new Account(Name = 'V537 acc');
            insert acc;
            List<Campaign> camps = new List<Campaign>{
                mkCampaign('A'), mkCampaign('B')};
            insert camps;
            a = camps[0].Id;
            b = camps[1].Id;
            Test.startTest();
            insert new List<Opportunity>{
                mkOpp('V537 won-A', acc.Id, 'Closed Won', 1000, a),
                mkOpp('V537 lost-A', acc.Id, 'Closed Lost', 500, a),
                mkOpp('V537 open-A', acc.Id, 'Prospecting', 700, a),
                mkOpp('V537 won-B', acc.Id, 'Closed Won', 250, b)
            };
            Test.stopTest();
            // Verifikation UNTER runAs (Prod-Fix): requery SOQLt die
            // Rollup-Felder; ausserhalb haette der Running-User ohne FLS
            // gearbeitet.
            Campaign ca = requery(a);
            System.assertEquals(0, ca.Leads_Sourced__c.intValue(),
                'keine Leads gesedet');
            System.assertEquals(0, ca.Converted_Leads__c.intValue());
            System.assertEquals(1000, ca.Won_Revenue__c.intValue(),
                'nur der won-Deal zaehlt (1000); lost 500 und open 700 nicht');
            Campaign cb = requery(b);
            System.assertEquals(250, cb.Won_Revenue__c.intValue());
        }
    }

    /** T2b: Amount-Aenderung eines won-Deals fliesst in die Kampagne ein. */
    @isTest
    static void amountChange_updatesWonRevenue() {
        Id a, dealId;
        User ru = mkRollupUser('B');
        System.runAs(ru) {
            Account acc = new Account(Name = 'V537 acc');
            insert acc;
            Campaign c = mkCampaign('Amount');
            insert c;
            a = c.Id;
            Opportunity won = mkOpp('V537 amount', acc.Id, 'Closed Won',
                                    1000, a);
            insert won;
            dealId = won.Id;
            Test.startTest();
            update new Opportunity(Id = dealId, Amount = 2500);
            Test.stopTest();
            System.assertEquals(2500, requery(a).Won_Revenue__c.intValue(),
                'Umwertung 1000 -> 2500 aktualisiert die Kampagne');
        }
    }

    /** T2c: Relink A -> B aktualisiert BEIDE Kampagnen (AC). */
    @isTest
    static void relink_updatesBothCampaigns() {
        Id a, b, dealId;
        User ru = mkRollupUser('C');
        System.runAs(ru) {
            Account acc = new Account(Name = 'V537 acc');
            insert acc;
            List<Campaign> camps = new List<Campaign>{
                mkCampaign('A'), mkCampaign('B')};
            insert camps;
            a = camps[0].Id;
            b = camps[1].Id;
            Opportunity won = mkOpp('V537 relink', acc.Id, 'Closed Won',
                                    1000, a);
            insert won;
            dealId = won.Id;
            Test.startTest();
            update new Opportunity(Id = dealId, CampaignId = b);
            Test.stopTest();
            System.assertEquals(0, requery(a).Won_Revenue__c.intValue(),
                'alte Kampagne verliert den Deal');
            System.assertEquals(1000, requery(b).Won_Revenue__c.intValue(),
                'neue Kampagne traegt ihn');
        }
    }

    /** T2d: won -> lost laesst die Revenue wieder fallen. */
    @isTest
    static void wonToLost_dropsRevenue() {
        Id a, dealId;
        User ru = mkRollupUser('D'); // Setup-DML VOR dem runAs-Block
        System.runAs(ru) {
            Account acc = new Account(Name = 'V537 acc');
            insert acc;
            Campaign c = mkCampaign('WonLost');
            insert c;
            a = c.Id;
            Opportunity won = mkOpp('V537 wl', acc.Id, 'Closed Won',
                                    1000, a);
            insert won;
            dealId = won.Id;
            Test.startTest();
            update new Opportunity(Id = dealId, StageName = 'Closed Lost',
                                   Loss_Reason__c = 'ZuTeuer');
            Test.stopTest();
            System.assertEquals(0, requery(a).Won_Revenue__c.intValue(),
                'verloren geWordener Deal zaehlt nicht mehr');
        }
    }

    /** T2e: Leads zaehlen pro Kampagne; Konvertierung erhoeht Converted. */
    @isTest
    static void leads_countAndConversionUpdate() {
        Id a, b;
        User ru = mkRollupUser('E');
        System.runAs(ru) {
            List<Campaign> camps = new List<Campaign>{
                mkCampaign('A'), mkCampaign('B')};
            insert camps;
            a = camps[0].Id;
            b = camps[1].Id;
            Test.startTest();
            List<Lead> leads = new List<Lead>{
                new Lead(Company = 'V537', LastName = 'L1',
                         Status = 'Open - Not Contacted', Campaign__c = a),
                new Lead(Company = 'V537', LastName = 'L2',
                         Status = 'Open - Not Contacted', Campaign__c = a),
                new Lead(Company = 'V537', LastName = 'L3',
                         Status = 'Open - Not Contacted', Campaign__c = b)
            };
            insert leads;
            Database.LeadConvert lc = new Database.LeadConvert();
            lc.setLeadId(leads[0].Id);
            lc.setConvertedStatus('Closed - Converted');
            // LeadOwnerDistribution (SCRUM-487) taggt frische Leads ggf. einem
            // QUEUE zu (00G-Prefix) — konvertierte Objekte duerfen aber nur
            // von USERn owned sein (gemessen 17.12.: Probe-Lead OwnerId=Queue,
            // ConvertLead -> REQUIRED_FIELD_MISSING [OwnerId]). Expliziter
            // Owner = Running User heilt das. Unter runAs(ru) ist der
            // Running User = ru (ein User, kein Queue).
            lc.setOwnerId(UserInfo.getUserId());
            Database.convertLead(lc);
            Test.stopTest();
            Campaign ca = requery(a);
            System.assertEquals(2, ca.Leads_Sourced__c.intValue(),
                'beide Leads der Kampagne A gezaehlt');
            System.assertEquals(1, ca.Converted_Leads__c.intValue(),
                'konvertierter Lead zaehlt als Kunde');
            Campaign cb = requery(b);
            System.assertEquals(1, cb.Leads_Sourced__c.intValue());
            System.assertEquals(0, cb.Converted_Leads__c.intValue());
        }
    }

    /** T2f: Lead-Relink (Kampagne A -> B) heilt beide (Umhaengen, Haus 416). */
    @isTest
    static void leadRelink_updatesBothCampaigns() {
        Id a, b, leadId;
        User ru = mkRollupUser('F');
        System.runAs(ru) {
            List<Campaign> camps = new List<Campaign>{
                mkCampaign('A'), mkCampaign('B')};
            insert camps;
            a = camps[0].Id;
            b = camps[1].Id;
            Lead l = new Lead(Company = 'V537', LastName = 'Relink',
                              Status = 'Open - Not Contacted',
                              Campaign__c = a);
            insert l;
            leadId = l.Id;
            Test.startTest();
            update new Lead(Id = leadId, Campaign__c = b);
            Test.stopTest();
            System.assertEquals(0, requery(a).Leads_Sourced__c.intValue(),
                'alte Kampagne verliert den Lead');
            System.assertEquals(1, requery(b).Leads_Sourced__c.intValue(),
                'neue Kampagne traegt ihn');
        }
    }

    /** Bulk: 100 Leads + 100 won-Deals ueber 5 Kampagnen — ein Enqueue pro
     * Trigger-Kontext, GROUP-BY-Vollrecompute, Governor-Limits gruen. */
    @isTest
    static void bulk_100Leads100Deals_governorGreen() {
        Id[] campIds = new Id[]{};
        User ru = mkRollupUser('G');
        System.runAs(ru) {
            List<Campaign> camps = new List<Campaign>();
            for (Integer i = 0; i < 5; i++) {
                camps.add(mkCampaign('Bulk' + i));
            }
            insert camps;
            for (Campaign c : camps) {
                campIds.add(c.Id);
            }
            Account acc = new Account(Name = 'V537 bulk acc');
            insert acc;
            Test.startTest();
            List<Lead> leads = new List<Lead>();
            List<Opportunity> opps = new List<Opportunity>();
            for (Integer i = 0; i < 100; i++) {
                Id camp = campIds[Math.mod(i, 5)];
                leads.add(new Lead(Company = 'V537', LastName = 'Bulk' + i,
                                   Status = 'Open - Not Contacted',
                                   Campaign__c = camp));
                opps.add(mkOpp('V537 bulk' + i, acc.Id, 'Closed Won',
                               100, camp));
            }
            insert leads;
            insert opps;
            Test.stopTest();
            // Verifikation UNTER runAs (Prod-Fix): die Bulk-Query SOQLt
            // Leads_Sourced__c/Won_Revenue__c.
            Integer totalLeads = 0;
            Integer totalRevenue = 0;
            for (Campaign c : [SELECT Leads_Sourced__c, Won_Revenue__c
                               FROM Campaign
                               WHERE Id IN :campIds]) {
                System.assertEquals(20, c.Leads_Sourced__c.intValue(),
                    'je Kampagne 20 von 100 Leads (Bulk-Verteilung)');
                System.assertEquals(2000, c.Won_Revenue__c.intValue(),
                    'je Kampagne 20 won-Deals x 100');
                totalLeads += c.Leads_Sourced__c.intValue();
                totalRevenue += c.Won_Revenue__c.intValue();
            }
            System.assertEquals(100, totalLeads, 'alle Leads gezaehlt (non-zero)');
            System.assertEquals(10000, totalRevenue, 'alle Deals gezaehlt (non-zero)');
        }
    }

    /** T2g (User-Anweisung 2026-12-17 + SCRUM-521 ADR-3 Verifikations-Probe):
     * ein User NUR mit Sales-PS relinkt einen Deal (Kampagne A -> B) — der
     * async Rollup laeuft in SYSTEM_MODE und schreibt die
     * Kampagnenzahlen trotzdem. Ab API 67 wuerde dieser Probe OHNE
     * SYSTEM_MODE an der FLS des acting Users scheitern (Sales hat keine
     * Edit-FLS auf Won_Revenue__c) — genau der regressionsfeste Beweis.
     * Relink statt Amount-Aenderung, damit das Haus-Trigger-Paar
     * OpportunityFollowupMonitorTrigger (Relevance-Filter: IsClosed/Amount)
     * nicht mitten in den Probeplatzt (gemessen: Validate
     * 0AfWU00000e1Z4j0AE -> CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY).
     *
     * Prod-Fix 17.12.: Setup-DML (mkSalesUser + mkRollupUser) VOR allen
     * runAs-Bloecken; Seed unter runAs(ru) (der Running-User/Prod-Validate-
     * User hat weder Campaign-CRUD noch Feld-FLS); Relink unter runAs
     * (sales) UNVERAENDERT — der Probe bleibt "User NUR mit Sales-PS";
     * Verifikation unter runAs(ru), denn der Sales-User hat keine Lese-FLS
     * auf Won_Revenue__c und koennte selbst nicht pruefen. */
    @isTest
    static void salesOnlyUser_dealChange_rollupWritesAnyway() {
        Id a, b, dealId;
        User sales = mkSalesUser();  // Setup-DML zuerst (MIXED_DML)
        User ru = mkRollupUser('S'); // Setup-DML zuerst (MIXED_DML)
        System.runAs(ru) {
            Account acc = new Account(Name = 'V537 sysmode acc');
            insert acc;
            List<Campaign> camps = new List<Campaign>{
                mkCampaign('SysModeA'), mkCampaign('SysModeB')};
            insert camps;
            a = camps[0].Id;
            b = camps[1].Id;
            Opportunity won = mkOpp('V537 sysmode', acc.Id, 'Closed Won',
                                    1000, a);
            insert won;
            dealId = won.Id;
        }
        // Business-DML unter runAs(sales) — ein Savepoint (MIXED_DML)
        System.runAs(sales) {
            Test.startTest();
            update new Opportunity(Id = dealId, CampaignId = b);
            Test.stopTest();
        }
        System.runAs(ru) {
            System.assertEquals(0, requery(a).Won_Revenue__c.intValue(),
                'alte Kampagne verliert den Deal — trotz Sales-FLS-Denial');
            System.assertEquals(1000, requery(b).Won_Revenue__c.intValue(),
                'SYSTEM_MODE-Rollup schreibt die Kampagnenzahlen trotz '
                    + 'Sales-FLS-Denial (Probe SCRUM-521 ADR-3)');
        }
    }

    /** T8 (CI-Coverage-Gate 2026-12-17, Run 50108210112): delete- und
     * undelete-Pfade fuer Lead UND Deal. Bis dahin deckten die Tests nur
     * insert/update — die Trigger blieben bei 50 % (2 von 4 Context-
     * Aesten) und der Handler bei 68,421 %, das Gate verlangt >= 75 % auf
     * jedem Deltakomponenten. */
    @isTest
    static void deleteUndelete_leadAndDeal_recalculateBoth() {
        Id campId;
        User ru = mkRollupUser('H');
        System.runAs(ru) {
            Account acc = new Account(Name = 'V537 acc-DU');
            insert acc;
            Campaign c = mkCampaign('DelUndel');
            insert c;
            campId = c.Id;
            Lead l = new Lead(Company = 'V537', LastName = 'DelUndel',
                              Status = 'Open - Not Contacted',
                              Campaign__c = campId);
            insert l;
            Opportunity won = mkOpp('V537 du-deal', acc.Id, 'Closed Won',
                                    900, campId);
            insert won;
            Test.startTest();
            delete l;      // onLeadDelete — sammelt die Kampagne
            undelete l;    // onLeadUndelete -> Insert-Pfad
            delete won;    // onOpportunityDelete
            undelete won;  // onOpportunityUndelete -> Insert-Pfad
            Test.stopTest();
            Campaign cAfter = requery(campId);
            System.assertEquals(1, cAfter.Leads_Sourced__c.intValue(),
                'undelete stellt den Lead wieder her — Rollup zaehlt ihn neu');
            System.assertEquals(900, cAfter.Won_Revenue__c.intValue(),
                'undelete stellt den won-Deal wieder her — Revenue neu');
        }
    }
}