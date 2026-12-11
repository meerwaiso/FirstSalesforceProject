/**
 * [SCRUM-527] Technisches AC3 (Negative-Access-Test gegen eingeschränkten
 * User — house-Regel: kein Ticket ohne) + AC7/AC8 (Hierarchie-Sichtbarkeit
 * positiv UND negativ) + FLS-Beweise im SCRUM449-Muster.
 *
 * Negative Beweise sind nur aussagekraeftig, wenn die Pruefung nicht aus
 * dem falschen Grund besteht: Opportunity-Objekt-Zugriff kommt vom Profil
 * (Precondition-Assert), Custom-Objekt-Zugriff allein vom PS (OWD Private,
 * keine Profil-Freigabe).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
@isTest
private class SCRUM527ForecastSharingFlsTest {

    private static Database.DMLOptions allowSave() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    private static User mkUser(String alias, Id managerId) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        return new User(
            ProfileId = p.Id,
            LastName = 'Fc527',
            Alias = alias,
            Email = alias + '@example.invalid',
            Username = alias + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles',
            ManagerId = managerId
        );
    }

    private static Opportunity mkOpp(Id ownerId, String stage, Date close,
                                     Decimal amt, Boolean committed) {
        return new Opportunity(
            Name = 'Fc527 ' + DateTime.now().getTime() + Math.random(),
            OwnerId = ownerId,
            StageName = stage,
            CloseDate = close,
            Amount = amt,
            Is_Committed__c = committed
        );
    }

    private static Id psId(String devName) {
        return [SELECT Id FROM PermissionSet WHERE Name = :devName LIMIT 1].Id;
    }

    /** Subjects aller Zeilen, die der running user ueber den Controller sieht. */
    private static Set<Id> visibleSubjects() {
        Set<Id> out = new Set<Id>();
        Map<String, Object> result = ForecastQuarterlyController.getTeamForecast();
        System.assertEquals('OK', result.get('status'),
            'Controller-Liefert Wand statt Daten — Precondition fehlgeschlagen');
        for (Forecast_Line__c l : (List<Forecast_Line__c>) result.get('lines')) {
            out.add(l.Subject__c);
        }
        return out;
    }

    // ---- ac7-Fixture via @TestSetup (eigene Transaktion) ------------------
    // dirY -> {mgrX -> repA, repB} und dirY -> {mgrZ -> repZ} (Peer-Zweig).
    // User + 6 PSAs liegen in EIGENER Transaktion, damit ac7s Recompute-DML
    // (non-setup) sich nicht mit Setup-DML mischt (MIXED_DML: upsert
    // allOrNone=false wuerde sonst still 0 Zeilen legen — house SCRUM-449/442;
    // FreezeTest/OverrideTest/RecomputeTest-Muster). techAC3/ac9 brauchen
    // KEINE @TestSetup-User (describe-only, eigene User f527fl/f527mg).
    @TestSetup
    static void setup() {
        User dirY = mkUser('f527dy', null);
        insert dirY;
        User mgrX = mkUser('f527mx', dirY.Id);
        User mgrZ = mkUser('f527mz', dirY.Id);
        insert new User[] { mgrX, mgrZ };
        User repA = mkUser('f527ra', mgrX.Id);
        User repB = mkUser('f527rb', mgrX.Id);
        User repZ = mkUser('f527rz', mgrZ.Id);
        insert new User[] { repA, repB, repZ };
        insert new PermissionSetAssignment[] {
            new PermissionSetAssignment(AssigneeId = repA.Id, PermissionSetId = psId('SCRUM527_Forecast_Read')),
            new PermissionSetAssignment(AssigneeId = repB.Id, PermissionSetId = psId('SCRUM527_Forecast_Read')),
            new PermissionSetAssignment(AssigneeId = repZ.Id, PermissionSetId = psId('SCRUM527_Forecast_Read')),
            new PermissionSetAssignment(AssigneeId = mgrX.Id, PermissionSetId = psId('SCRUM527_Forecast_Manager')),
            new PermissionSetAssignment(AssigneeId = mgrZ.Id, PermissionSetId = psId('SCRUM527_Forecast_Manager')),
            new PermissionSetAssignment(AssigneeId = dirY.Id, PermissionSetId = psId('SCRUM527_Forecast_Manager'))
        };
    }

    // Laedt einen @TestSetup-User per Alias (test-hygiene-Gate erlaubt Alias;
    // nur Username/Email-Praedicate sind verboten).
    private static User u(String alias) {
        return [SELECT Id, ManagerId FROM User WHERE Alias = :alias LIMIT 1];
    }

    @isTest
    static void techAC3_flsNegativeWithoutPS_positiveWithReadPS() {
        User u = mkUser('f527fl', null);
        insert u;

        // NEGATIV: ohne PS — die drei Forecast-Objekte sind unzuganglich,
        // Is_Committed__c fuer niemanden sichtbar (neues Custom Field ist
        // per Default FLS-gated — house SCRUM416/449).
        System.runAs(u) {
            // Precondition (house SCRUM449): das Opportunity-Objekt selbst
            // ist ueber das Profil zugaenglich — sonst bestuenden die
            // Feld-Asserts aus dem falschen Grund.
            System.assertEquals(true,
                Opportunity.SObjectType.getDescribe().isAccessible(),
                'Precondition: Standard User hat Opportunity-Objektzugriff');
            System.assertEquals(false,
                Forecast_Line__c.SObjectType.getDescribe().isAccessible(),
                'Tech-AC3: Forecast_Line__c ohne PS unzuganglich');
            System.assertEquals(false,
                Forecast_Snapshot__c.SObjectType.getDescribe().isAccessible(),
                'Tech-AC3: Forecast_Snapshot__c ohne PS unzuganglich');
            System.assertEquals(false,
                Forecast_Correction__c.SObjectType.getDescribe().isAccessible(),
                'Tech-AC3: Forecast_Correction__c ohne PS unzuganglich');
            System.assertEquals(false,
                Opportunity.Is_Committed__c.getDescribe().isAccessible(),
                'Tech-AC3: Is_Committed__c ohne PS unsichtbar');
        }

        // POSITIV: mit _Read — Objekte offen, Felder lesbar, aber die
        // gerechneten Betrachterfelder bleiben read-only.
        insert new PermissionSetAssignment(
            AssigneeId = u.Id,
            PermissionSetId = psId('SCRUM527_Forecast_Read'));
        System.runAs(u) {
            System.assertEquals(true,
                Forecast_Line__c.SObjectType.getDescribe().isAccessible(),
                'Mit _Read: Forecast_Line__c zugaenglich');
            System.assertEquals(true,
                Forecast_Snapshot__c.SObjectType.getDescribe().isAccessible(),
                'Mit _Read: Forecast_Snapshot__c zugaenglich');
            System.assertEquals(true,
                Forecast_Line__c.Won_Amount__c.getDescribe().isAccessible(),
                'Mit _Read: Betraege lesbar');
            System.assertEquals(false,
                Forecast_Line__c.Won_Amount__c.getDescribe().isUpdateable(),
                '_Read traegt kein Edit auf gerechnete Felder');
            System.assertEquals(false,
                Forecast_Line__c.Override_Committed_Amount__c.getDescribe().isUpdateable(),
                '_Read traegt kein Edit auf Override-Felder');
            System.assertEquals(true,
                Opportunity.Is_Committed__c.getDescribe().isAccessible(),
                'Mit _Read: Is_Committed__c sichtbar');
            System.assertEquals(true,
                Opportunity.Is_Committed__c.getDescribe().isUpdateable(),
                'Design: _Read traegt Read+Edit auf Is_Committed__c');
        }
    }

    @isTest
    static void ac9_managerPS_grantsOverrideEdit_whichReadPSDoesNot() {
        User m = mkUser('f527mg', null);
        insert m;

        // Ohne PS: kein Override-Edit (Objekt unzuganglich).
        System.runAs(m) {
            System.assertEquals(false,
                Forecast_Line__c.Override_Committed_Amount__c.getDescribe().isUpdateable(),
                'Ohne PS kein Override-Edit');
        }

        insert new PermissionSetAssignment(
            AssigneeId = m.Id,
            PermissionSetId = psId('SCRUM527_Forecast_Manager'));
        System.runAs(m) {
            System.assertEquals(true,
                Forecast_Line__c.Override_Committed_Amount__c.getDescribe().isUpdateable(),
                'AC9: _Manager darf Override-Betrag setzen');
            System.assertEquals(true,
                Forecast_Line__c.Override_Reason__c.getDescribe().isUpdateable(),
                'AC10: _Manager darf Grund setzen');
            System.assertEquals(true,
                Forecast_Line__c.Override_By__c.getDescribe().isUpdateable(),
                'Design: By/Date im User-Mode gesetzt -> Edit noetig');
            System.assertEquals(true,
                Forecast_Line__c.Override_Date__c.getDescribe().isUpdateable(),
                'Design: By/Date im User-Mode gesetzt -> Edit noetig');
            System.assertEquals(false,
                Forecast_Line__c.Won_Amount__c.getDescribe().isUpdateable(),
                'Auch _Manager darf gerechnete Felder nicht change\'n');
        }
    }

    @isTest
    static void ac7_hierarchyVisibility_positiveAndNegative() {
        // dirY -> {mgrX -> repA, repB} und dirY -> {mgrZ -> repZ} (Peer-Zweig)
        // aus @TestSetup (User + PSA in EIGENER Transaktion — MIXED_DML-Fix).
        User dirY = u('f527dy');
        User mgrX = u('f527mx');
        User mgrZ = u('f527mz');
        User repA = u('f527ra');
        User repZ = u('f527rz');

        Date today = Date.today();
        Test.startTest();
        // Je ein Deal pro Zweig, damit beide Subtree-Zeilen existieren.
        // Geschaefts-DML unter runAs; Zeilen ueber recompute() DIREKT im
        // Main-Context (CLI-User = SysAdmin), weil der Trigger-Batch sonst
        // als repA/repZ an der Edit-FLS scheitert. Die PSA liegt in
        // @TestSetup (eigene Transaktion) — kein MIXED_DML mehr.
        System.runAs(repA) {
            insert mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
        }
        System.runAs(repZ) {
            insert mkOpp(repZ.Id, 'Closed Won', today, 8000, false);
        }
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id, repZ.Id });
        Test.stopTest();

        // AC7 POSITIV + NEGATIV: mgrX sieht sich + seinen Rep — nicht das
        // Peer-Team (repZ/mgrZ) und nicht die eigene Vorgesetzten-Zeile.
        System.runAs(mgrX) {
            Set<Id> visible = visibleSubjects();
            System.assertEquals(2, visible.size(),
                'AC7: mgrX sieht genau sich + repA');
            System.assert(visible.contains(mgrX.Id) && visible.contains(repA.Id),
                'AC7: eigener Rollup + Subtree-Rep sichtbar');
            System.assert(!visible.contains(repZ.Id) && !visible.contains(mgrZ.Id),
                'AC7: Peer-Team (mgrZ/repZ) darf NICHT sichtbar sein');
            System.assert(!visible.contains(dirY.Id),
                'AC7: Zeilen des Vorgesetzten sind nicht abwaerts sichtbar');
        }

        // AC7 MEHREBENIG: dirY sieht den gesamten Subtree (beide Zweige).
        System.runAs(dirY) {
            Set<Id> visible = visibleSubjects();
            System.assertEquals(5, visible.size(),
                'AC7: dirY sieht alle 5 Subjecte beider Zweige');
            System.assert(
                visible.containsAll(new Set<Id>{ dirY.Id, mgrX.Id, mgrZ.Id, repA.Id, repZ.Id }),
                'AC7: kompletter Subtree sichtbar');
        }

        // AC7/AC8 NEGATIV: ein Rep sieht nur sich — der Peer-Rep liegt ihm
        // ferne (Shares gehen nur aufwaerts).
        System.runAs(repA) {
            Set<Id> visible = visibleSubjects();
            System.assertEquals(1, visible.size(),
                'AC7/AC8: Rep sieht nur eigene Zeilen');
            System.assert(visible.contains(repA.Id), 'eigene Zeile sichtbar');
        }
    }
}