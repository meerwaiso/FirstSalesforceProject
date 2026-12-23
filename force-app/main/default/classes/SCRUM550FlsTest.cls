/**
 * [SCRUM-550] AC12 — FLS-Negativtest + Rollen-Matrix (ADR-8).
 *
 * Muster: SCRUM424FirstResponseFlsTest (Haus): describe-Reflexion
 * UNTER runAs + Query mit WITH USER_MODE — ohne USER_MODE laeuft Apex
 * im Systemmodus und der Test ist bauartbedingt gruen.
 *
 * Falsifizierbarkeit (Memory 430/470: kein System.assert(false) in
 * try): Negativ-Leg assertet isAccessible()==false auf Engine-/
 * Buchungs-Feldern fuer einen User OHNE SCRUM550-PS; Positiv-Leg je
 * Rolle die editable-Matrix aus ADR-8. Beide Legs kippen, wenn die
 * PS-Grants falsch sind — der Test kann nicht versehentlich gruen
 * bleiben.
 *
 * House-Shape: Setup-DML (User + PSA) strikt VOR dem runAs-Block
 * (MIXED_DML), ein runAs-Block pro Methode.
 *
 * @author developer-agent
 * @date 2026-12-22
 */
@isTest
private class SCRUM550FlsTest {

    private static final List<String> PS_NAMES = new List<String>{
        'SCRUM550_Agent', 'SCRUM550_Teamleitung', 'SCRUM550_Innendienst' };

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        String alias = ('k550f' + tag).length() > 8
            ? ('k550f' + tag).substring(0, 8) : ('k550f' + tag);
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Kontingent' + tag,
            Alias = alias,
            Email = 's550f' + tag + '_' + stamp + '@example.invalid',
            Username = 's550f' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true // Objekt-Edit nicht capped (537)
        );
        insert u; // Setup-DML (MIXED_DML: VOR allem fachlichen)
        return u;
    }

    private static void assignPS(User u, List<String> names) {
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name IN :names];
        System.assertEquals(names.size(), ps.size(),
            'precondition: angeforderte PS existieren: ' + names);
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (PermissionSet p : ps) {
            psa.add(new PermissionSetAssignment(
                AssigneeId = u.Id, PermissionSetId = p.Id));
        }
        insert psa; // Setup-DML
    }

    // ------------------------------------------------- AC12 Negativ

    /**
     * User OHNE jede SCRUM550-PS: die neuen Felder sind nicht
     * accessible (describe unter runAs), die USER_MODE-Query wirft oder
     * liefert keine Zeile. Waere die PS-Zuweisung/.granten falsch,
     * kippt dieser Test rot — er ist der Negativ-Beleg fuer AC12.
     */
    @isTest
    static void ac12_userWithoutPS_cannotReadNewFields() {
        User u = mkUser('f0');
        // KEINE assignPS — bewusst.
        System.runAs(u) {
            System.assertEquals(false,
                Stundenblock__c.Rest_Stunden__c.getDescribe().isAccessible(),
                'AC12: Engine-Space ohne PS nicht accessible');
            System.assertEquals(false,
                Stundenblock__c.Ablaufdatum__c.getDescribe().isAccessible(),
                'AC12: Block-Feld ohne PS nicht accessible');
            System.assertEquals(false,
                Zeitbuchung__c.Dauer_Stunden__c.getDescribe().isAccessible(),
                'AC12: Buchungs-Feld ohne PS nicht accessible');
            System.assertEquals(false,
                Stundenverbrauch__c.Zugebuchte_Stunden__c.getDescribe().isAccessible(),
                'AC12: Verbrauchs-Feld ohne PS nicht accessible');
            System.assertEquals(false,
                Account.Kontingent_Reststunden__c.getDescribe().isAccessible(),
                'AC12: Account-Summenfeld ohne PS nicht accessible');

            // USER_MODE-Query: wirft (kein Objektzugriff) oder 0 Zeilen.
            Integer rows = -1;
            try {
                rows = [SELECT Id FROM Stundenblock__c
                        WITH USER_MODE LIMIT 1].size();
            } catch (Exception e) {
                rows = 0; // wirft = kein Zugriff, ebenso akzeptiert
            }
            System.assertEquals(0, rows,
                'AC12: ohne PS keine Block-Zeile sichtbar (USER_MODE)');
        }
    }

    // ------------------------------------------------- ADR-8 Positiv: Agent

    /** Agent: Buchungs-Felder editierbar, Engine-Space read-only,
     *  Account-Summe read-only, Verbrauchs-Entscheidung read-only. */
    @isTest
    static void agentPS_editableMatrix() {
        User u = mkUser('f1');
        assignPS(u, new List<String>{ 'SCRUM550_Agent' });
        System.runAs(u) {
            // Editierbar (eigene Buchungs-Felder, ADR-8):
            System.assertEquals(true,
                Zeitbuchung__c.Dauer_Stunden__c.getDescribe().isAccessible(),
                'Agent: Buchungs-Feld accessible');
            System.assertEquals(true,
                Zeitbuchung__c.Dauer_Stunden__c.getDescribe().isUpdateable(),
                'Agent: Dauer_Stunden__c editierbar');
            System.assertEquals(true,
                Zeitbuchung__c.Buchungsdatum__c.getDescribe().isUpdateable(),
                'Agent: Buchungsdatum__c editierbar');

            // Engine-Space: readable, NICHT editierbar:
            System.assertEquals(false,
                Zeitbuchung__c.Faktor__c.getDescribe().isUpdateable(),
                'Agent: Faktor__c ist Engine-Space');
            System.assertEquals(false,
                Stundenblock__c.Rest_Stunden__c.getDescribe().isUpdateable(),
                'Agent: Rest_Stunden__c ist Engine-Space');
            System.assertEquals(true,
                Stundenblock__c.Rest_Stunden__c.getDescribe().isAccessible(),
                'Agent: Rest_Stunden__c lesbar (R auf Stundenblock)');
            System.assertEquals(false,
                Account.Kontingent_Reststunden__c.getDescribe().isUpdateable(),
                'Agent: Account-Summe read-only');
            System.assertEquals(false,
                Stundenverbrauch__c.Ueberzug_Entscheidung__c.getDescribe().isUpdateable(),
                'Agent: Entscheidung read-only (ADR-8)');
            // SCRUM-551/ADR-5 rev: Case-Mirror — readable, nie editierbar.
            System.assertEquals(true,
                Stundenverbrauch__c.Case__c.getDescribe().isAccessible(),
                'Agent: Case__c lesbar (SCRUM-551)');
            System.assertEquals(false,
                Stundenverbrauch__c.Case__c.getDescribe().isUpdateable(),
                'Agent: Case__c read-only (Engine-Spiegel, ADR-5 rev)');

            // USER_MODE-Query laeuft (Objekt-Zugriff R):
            Integer rows = [SELECT Id FROM Stundenblock__c
                            WITH USER_MODE LIMIT 1].size();
            System.assertEquals(0, rows,
                'Query fuehrt ohne Exception aus (keine sichtbaren Zeilen, OWD Private)');
        }
    }

    // ------------------------------------------------- ADR-8 Positiv: Teamleitung

    /** Teamleitung: Entscheidung + Kommentar editierbar, Verbrauchs-
     *  Zahlen read-only, Config read-only. */
    @isTest
    static void teamleitungPS_editableMatrix() {
        User u = mkUser('f2');
        assignPS(u, new List<String>{ 'SCRUM550_Teamleitung' });
        System.runAs(u) {
            System.assertEquals(true,
                Stundenverbrauch__c.Ueberzug_Entscheidung__c.getDescribe().isUpdateable(),
                'TL: Entscheidung editierbar (ADR-8)');
            System.assertEquals(true,
                Stundenverbrauch__c.Entscheid_Kommentar__c.getDescribe().isUpdateable(),
                'TL: Kommentar editierbar (ADR-8)');
            // SCRUM-551/ADR-5 rev: Case-Mirror — readable, nie editierbar.
            System.assertEquals(true,
                Stundenverbrauch__c.Case__c.getDescribe().isAccessible(),
                'TL: Case__c lesbar (SCRUM-551)');
            System.assertEquals(false,
                Stundenverbrauch__c.Case__c.getDescribe().isUpdateable(),
                'TL: Case__c read-only (Engine-Spiegel, ADR-5 rev)');
            System.assertEquals(false,
                Stundenverbrauch__c.Zugebuchte_Stunden__c.getDescribe().isUpdateable(),
                'TL: Verbrachs-Zahl read-only');
            System.assertEquals(false,
                Stundenblock__c.Rest_Stunden__c.getDescribe().isUpdateable(),
                'TL: Engine-Space read-only');
            System.assertEquals(false,
                Kontingent_Config__c.Fast_Leer_Prozent__c.getDescribe().isUpdateable(),
                'TL: Config nur Read (ADR-8)');
            System.assertEquals(true,
                Kontingent_Config__c.Fast_Leer_Prozent__c.getDescribe().isAccessible(),
                'TL: Config lesbar');
        }
    }

    // ------------------------------------------------- ADR-8 Positiv: Innendienst

    /** Innendienst: Block-Stammdaten editierbar, Engine-Space
     *  (Rest/Notify) read-only, Feiertag/Config editierbar. */
    @isTest
    static void innendienstPS_editableMatrix() {
        User u = mkUser('f3');
        assignPS(u, new List<String>{ 'SCRUM550_Innendienst' });
        System.runAs(u) {
            System.assertEquals(true,
                Stundenblock__c.Ablaufdatum__c.getDescribe().isUpdateable(),
                'ID: Block-Stammdaten editierbar');
            System.assertEquals(true,
                Stundenblock__c.Anfangs_Stunden__c.getDescribe().isUpdateable(),
                'ID: Anfangs_Stunden editierbar (UI-Guard bleibt Trigger)');
            System.assertEquals(false,
                Stundenblock__c.Rest_Stunden__c.getDescribe().isUpdateable(),
                'ID: Rest_Stunden__c Engine-Space, nie editierbar');
            System.assertEquals(false,
                Stundenblock__c.Notify_Low_Stock__c.getDescribe().isUpdateable(),
                'ID: Notify_* Engine-Space');
            System.assertEquals(false,
                Stundenblock__c.Notify_Ablauf__c.getDescribe().isUpdateable(),
                'ID: Notify_* Engine-Space');
            System.assertEquals(true,
                Feiertag__c.Datum__c.getDescribe().isUpdateable(),
                'ID: Feiertag pflegbar (ADR-8)');
            System.assertEquals(true,
                Kontingent_Config__c.Fast_Leer_Prozent__c.getDescribe().isUpdateable(),
                'ID: Config pflegbar (ADR-8)');
            System.assertEquals(false,
                Zeitbuchung__c.Dauer_Stunden__c.getDescribe().isAccessible(),
                'ID: keine Buchungs-Felder (ADR-8: nur Block/Feiertag/Config/Abschluss)');
        }
    }
}