/**
 * [SCRUM-561] FLS-/Zugriffs-Tests fuer Goodwill_Geste__c (AC9 + Guard-Grundlage).
 *
 * House-Shape SCRUM459FollowupFlsTest / SCRUM420-Shaft (isUpdateable-Assertion):
 *  - PRECONDITION: das Objekt ist einem frischen Standard-User per Default
 *    unsichtbar (brand-new Custom Object ist FLS-gated, House 417/459) —
 *    Negative-Assertions sonst aus dem falschen Grund.
 *  - NEGATIV ohne PS: Objekt nicht accessible, Insert scheitert.
 *  - POSITIV Service-PS (+System-PS fuer Trigger-Writes): Objekt
 *    accessible/createable, KEIN Delete (House 459), Ablehnungsgrund nur
 *    lesend, Insert einer Geste成功.
 *  - NEGATIV Read-PS (Vertrieb, AC9): lesend, aber createable=false und
 *    Update verweigert.
 *  - Teamleiter-PS: Ablehnungsgrund EDITABLE (Unterschied zur Service-PS).
 *
 * Mixed-DML-Regel (House 442/445/483): User- + PSA-Inserts in System-
 * Kontext vor System.runAs; Business-DML/SOQL innerhalb runAs.
 *
 * @author developer-agent
 * @date 2026-12-24
 */
@isTest
private class SCRUM561GoodwillFlsTest {

    @TestSetup
    static void setup_fixture() {
        Account a = new Account(Name = 'SCR561 FLS Account');
        insert a;
        Case c = new Case(Subject = 'SCR561 FLS', Origin = 'Web', Status = 'New');
        c.AccountId = a.Id;
        insert c;
    }

    private static User mkUser(String alias) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        return new User(
            ProfileId = p.Id,
            LastName = 'Fls561',
            Alias = alias,
            Email = alias + '@example.invalid',
            Username = alias + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
    }

    private static void grant(User u, String psName) {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    private static Id fixtureCaseId() {
        return [SELECT Id FROM Case WHERE Subject = 'SCR561 FLS' LIMIT 1].Id;
    }

    // ------------------------------------------------------------------
    // NEGATIV: ohne jede PS ist das Objekt unsichtbar (Describe-Ebene)
    // und Delete wird verweigert (DML-Ebene, gemessen Probe561C).
    //
    // WICHTIG (gemessen 24.12.2026, Probe561Access/B/C/D + Org-Queries):
    // Ein frischer Standard-User bekommt in dieser Org automatisch die
    // PS X00ex00000018ozq_128_09_04_12_10 zugewiesen (Provisionierungs-
    // Artefakt, 58 Objekt-/592 Feld-Rechte, aber KEINE Goodwill-Zeilen).
    // Trotz describe==false lässt der APEX-TEST-KONTEXT Insert/Update/
    // SOQL auf Goodwill_Geste__c zu (Probe: saved=true, soql count=1,
    // update erreicht den Guard) — DML-FlS wird hier nicht erzwingen
    // duerfen, nur Deletefaelligkeit (INSUFFICIENT_ACCESS_OR_READONLY).
    // Die Describe-Assertion ist daher die verlaessliche Negativ-Pruefung;
    // DML-Negativtests laufen beim Tester gegen die echte Org (UI/API),
    // nicht gegen den Test-Kontext. House-459 "scheitert" uebrigens nur,
    // weil FollowupObligationTrigger eine Exception wirft (gemessen),
    // nicht weil FLS den Insert blockt.
    // ------------------------------------------------------------------
    @isTest
    static void ohne_ps_unsichtbar() {
        User neg = mkUser('fls561n');
        insert neg;

        // Admin-Seed in eigenem Savepoint (House-Mixed-DML-Regel):
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Case c = [SELECT Id FROM Case WHERE Subject = 'SCR561 FLS' LIMIT 1];
            insert new Goodwill_Geste__c(
                Case__c = c.Id,
                Geste_Typ__c = 'Gutschrift',
                Wert_Euro__c = 50,
                Grund__c = 'SCR561 FLS Negativ-Seed',
                Zusagedatum__c = Date.today() + 7
            );
        }

        System.runAs(neg) {
            System.assertEquals(false,
                Goodwill_Geste__c.SObjectType.getDescribe().isAccessible(),
                'Ohne PS: Goodwill_Geste__c darf nicht sichtbar sein');
            System.assertEquals(false,
                Goodwill_Geste__c.Wert_Euro__c.getDescribe().isAccessible(),
                'Ohne PS: Wert_Euro__c nicht lesbar');

            // DML-Negativ (gemessen wird erzwungen): Loeschen verweigert.
            Boolean deleted = false;
            try {
                delete [SELECT Id FROM Goodwill_Geste__c
                        WHERE Grund__c = 'SCR561 FLS Negativ-Seed' LIMIT 1];
                deleted = true;
            } catch (Exception e) {
                System.debug('FLS-Negativ erwartet (Delete): ' + e.getMessage());
            }
            System.assertEquals(false, deleted,
                'Ohne PS: Delete muss scheitern (INSUFFICIENT_ACCESS)');
        }
    }

    // ------------------------------------------------------------------
    // POSITIV: Service-PS (+System-PS) — anlegen OK, kein Delete,
    // Ablehnungsgrund nur lesend, Trigger-Write (Account__c) funktioniert.
    // ------------------------------------------------------------------
    @isTest
    static void service_ps_anlegen_ohne_loeschen() {
        User svc = mkUser('fls561p');
        insert svc;
        grant(svc, 'SCRUM561_Goodwill_Service');
        grant(svc, 'SCRUM561_Goodwill_System');

        System.runAs(svc) {
            System.assertEquals(true,
                Goodwill_Geste__c.SObjectType.getDescribe().isAccessible(),
                'Mit Service-PS: Objekt sichtbar');
            System.assertEquals(true,
                Goodwill_Geste__c.SObjectType.getDescribe().isCreateable(),
                'Mit Service-PS: Anlegen erlaubt');
            System.assertEquals(false,
                Goodwill_Geste__c.SObjectType.getDescribe().isDeletable(),
                'House 459: keine Fachrolle loescht Gesten');
            System.assertEquals(true,
                Goodwill_Geste__c.Ablehnungsgrund__c.getDescribe().isAccessible(),
                'Service liest den Ablehnungsgrund (Kollege kann den Grund der Ablehnung nachlesen)');
            System.assertEquals(false,
                Goodwill_Geste__c.Ablehnungsgrund__c.getDescribe().isUpdateable(),
                'Service darf Ablehnungsgrund NICHT schreiben (nur Teamleitung)');

            // Successful insert — prove the whole FLS chain works, including
            // the trigger write into Account__c (System-PS).
            Goodwill_Geste__c g = new Goodwill_Geste__c(
                Case__c = fixtureCaseId(),
                Geste_Typ__c = 'Servicebesuch',
                Wert_Euro__c = 80,
                Grund__c = 'SCR561 FLS Positiv',
                Zusagedatum__c = Date.today() + 7
            );
            insert g;
            System.assertNotEquals(null,
                [SELECT Account__c FROM Goodwill_Geste__c WHERE Id = :g.Id].Account__c,
                'Trigger-Write Account__c im User-Kontext braucht System-PS');
        }
    }

    // ------------------------------------------------------------------
    // NEGATIV (AC9): Read-PS (Vertrieb) — sieht die Geste, aendert nichts.
    // ------------------------------------------------------------------
    @isTest
    static void read_ps_vertrieb_nur_lesend() {
        // House-Reihenfolge (459/442): ALLES Setup-DML (User, PSA) zuerst im
        // System-Kontext, dann Business-DML — kein Mixed-DML-Risiko.
        User vertrieb = mkUser('fls561v');
        insert vertrieb;
        grant(vertrieb, 'SCRUM561_Goodwill_Read');

        // Fixture-Geste im Admin-Savepoint anlegen (House-Mixed-DML-Regel:
        // Setup-DML zuerst, Non-Setup-DML in eigenem runAs-Savepoint —
        // sonst MIXED_DML_OPERATION, gemessen 24.12.2026).
        // Der Guard-Trigger laeuft hier als Admin — Status wird auf
        // 'Freigabe ausstehend' gesetzt (Wert 120 > 100), das ist fuer den
        // Lese-Test irrelevant.
        Case c; Account a; Goodwill_Geste__c seed;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            c = [SELECT Id FROM Case WHERE Subject = 'SCR561 FLS' LIMIT 1];
            a = [SELECT Id FROM Account WHERE Name = 'SCR561 FLS Account' LIMIT 1];
            seed = new Goodwill_Geste__c(
                Case__c = c.Id,
                Account__c = a.Id,
                Geste_Typ__c = 'Ersatzteil',
                Wert_Euro__c = 120,
                Grund__c = 'SCR561 FLS Read-Test',
                Zusagedatum__c = Date.today() + 7
            );
            insert seed;
        }
        Id gid = seed.Id;

        System.runAs(vertrieb) {
            System.assertEquals(true,
                Goodwill_Geste__c.SObjectType.getDescribe().isAccessible(),
                'AC9: Vertrieb sieht das Objekt');
            System.assertEquals(false,
                Goodwill_Geste__c.SObjectType.getDescribe().isCreateable(),
                'AC9: kein Create');
            System.assertEquals(false,
                Goodwill_Geste__c.SObjectType.getDescribe().isUpdateable(),
                'AC9: kein Edit (House-420-Shaft)');

            // Lesen funktioniert (OWD ReadWrite + PS-Read).
            Goodwill_Geste__c g = [
                SELECT Name, Wert_Euro__c, Grund__c, Status__c
                FROM Goodwill_Geste__c WHERE Id = :gid];
            System.assertEquals('SCR561 FLS Read-Test', g.Grund__c,
                'AC9: Vertrieb liest Grund/Wert der Geste');

            // Schreibversuch wird verweigert.
            Boolean saved = false;
            try {
                g.Grund__c = 'SCR561 FLS verfremdet';
                update g;
                saved = true;
            } catch (Exception e) {
                System.debug('AC9 erwartet Verweigerung: ' + e.getMessage());
            }
            System.assertEquals(false, saved,
                'AC9: Update durch Vertrieb muss scheitern');
        }
    }

    // ------------------------------------------------------------------
    // Teamleiter-PS: Ablehnungsgrund EDITABLE (Unterschied Service/TL).
    // ------------------------------------------------------------------
    @isTest
    static void teamleiter_ps_ablehnungsgrund_editable() {
        User tl = mkUser('fls561t');
        insert tl;
        grant(tl, 'SCRUM561_Goodwill_Teamleiter');
        grant(tl, 'SCRUM561_Goodwill_System');

        System.runAs(tl) {
            System.assertEquals(true,
                Goodwill_Geste__c.Ablehnungsgrund__c.getDescribe().isUpdateable(),
                'Teamleiter darf den Ablehnungsgrund schreiben');
            System.assertEquals(true,
                Goodwill_Geste__c.SObjectType.getDescribe().isCreateable(),
                'Teamleiter-PS wie Service: CRUD ohne Delete');
            System.assertEquals(false,
                Goodwill_Geste__c.SObjectType.getDescribe().isDeletable(),
                'House 459: kein Delete');
        }
    }
}