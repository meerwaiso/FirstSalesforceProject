/**
 * [SCRUM-566] Test-Fixtures (public, wie SCRUM504TestFixtures — fuer Prod-Drift-Gate
 * sichtbar). Legt Standard-User + PSen an (Setup-DML im Systemkontext, VOR jeder
 * Business-DML — Haus SCRUM-442 Cause B / 504 / 565CaseGuard).
 *
 * fixtureUser(): traegt SCRUM565_Einsatz_Disposition (CUD auf Einsatz__c/Einsatz_Geraet__c,
 * Account-Anlage wie in SCRUM565CaseGuardTest gemessen) + SCRUM566_Lager + _System
 * (CUD auf alle 8 neuen Objekte). Ist damit NICHT "nur Techniker" — Van-Grenze greift nicht.
 */
public without sharing class SCRUM566TestFixtures {

    private static Integer n = 0;

    public static User mkUser(String tag, List<String> psNames) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(System.now().getTime());
        String t = (tag == null || tag == '') ? 'x' : tag.replace(' ', '').replace('-', '');
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Scr566F',
            Alias = 'scr566',
            Email = 'scr566fix_' + t + '_' + stamp + '_' + (n++) + '@example.invalid',
            Username = 'scr566fix_' + t + '_' + stamp + '_' + (n++) + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // Setup-DML — zuerst, Systemkontext
        for (String psName : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            System.assert(ps != null, 'PS ' + psName + ' fehlt in der Org (Phase 3 deployt?)');
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    /**
     * Haupt-Fixture-User fuer Business-DML (legt alles an, bucht ueberall).
     * SCRUM431_Wartungsvertrag_Teamleitung: Feld-Edit auf Account.Wartungsvertrag__c
     * fuer den AK8-Snapshot-Test (Kunde mit/ohne Vertrag).
     */
    public static User fixtureUser(String tag) {
        return mkUser(tag + 'F', new List<String>{
            'SCRUM565_Einsatz_Disposition', 'SCRUM566_Lager', 'SCRUM566_System',
            'SCRUM431_Wartungsvertrag_Teamleitung'});
    }

    /**
     * Seed-User fuer Geraete-Stammdaten (AK6 Wiederfehlschlag): Delivered_Device__c
     * ist ueber 565-Disp NUR lesbar (gemessen), CUD kommt aus SCRUM564_QM_Manage;
     * Einsatz_Geraet__c-CUD kommt aus SCRUM565_Einsatz_Disposition.
     */
    public static User geraeteUser(String tag) {
        return mkUser(tag + 'G', new List<String>{'SCRUM564_QM_Manage', 'SCRUM565_Einsatz_Disposition'});
    }

    /** Techniker-User NUR mit 566-Tech-PS (fuer Van-Grenze-Negativa). */
    public static User technikerUser(String tag) {
        return mkUser(tag + 'T', new List<String>{'SCRUM566_Techniker'});
    }

    /** Disposition-User nur mit 566-Disp-PS. */
    public static User dispUser(String tag) {
        return mkUser(tag + 'D', new List<String>{'SCRUM566_Disposition'});
    }

    /** Serviceleitung-User nur mit 566-SL-PS. */
    public static User leitungUser(String tag) {
        return mkUser(tag + 'S', new List<String>{'SCRUM566_Serviceleitung'});
    }

    /** Eindeutige Teilenummer pro Test (Unique-Index + Trigger-Check, case-insensitiv). */
    public static String teilNummer(String tag) {
        return 'T566' + tag + System.now().getTime() + (n++);
    }

    /** Account (Kunde) — muss inside runAs(fixtureUser) angelegt werden. */
    public static Account kunde(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    /**
     * Einsatz mit Kunde + Techniker + Status + Termin — inside runAs(fixtureUser).
     *
     * Der 565-EinsatzTrigger hat Planungs-Gates (Qualifikation/Abwesenheit/Wochentag);
     * Test-Fixtures umschalten sie wie SCRUM565CaseGuardTest (Zeile 383:
     * EinsatzHandler.suppressPlanungGuards = true um die Fixture-DML).
     *
     * Kunde__c (Account) ist PFLICHTFELD auf Einsatz__c (gemessen) — der
     * fixtureUser traegt SCRUM565_Einsatz_Disposition, mit dem SCRUM565CaseGuardTest
     * accounts+einsaetze inside runAs anlegt (gemessen gruen in CI).
     */
    public static Einsatz__c einsatz(Id kundeId, Id technikerId, String status,
                                     String dringlichkeit, DateTime start) {
        EinsatzHandler.suppressPlanungGuards = true;
        try {
            Einsatz__c e = new Einsatz__c(
                Kunde__c = kundeId, Techniker__c = technikerId, Status__c = status,
                Dringlichkeit__c = dringlichkeit, Start_Zeitpunkt__c = start);
            insert e;
            return e;
        } finally {
            EinsatzHandler.suppressPlanungGuards = false;
        }
    }

    /** Ersatzteil mit eindeutiger Nummer — inside runAs(fixtureUser). */
    public static Ersatzteil__c teil(String tag, Decimal mindest) {
        Ersatzteil__c t = new Ersatzteil__c(
            Nummer__c = teilNummer(tag), Name = 'Teil ' + tag, Mindestmenge__c = mindest);
        insert t;
        return t;
    }

    /** ZL-Bestand-Zeile (startet bei 0 — AK2) — inside runAs(fixtureUser). */
    public static Lagerbestand__c zlRow(Id teilId) {
        Lagerbestand__c z = new Lagerbestand__c(
            Ersatzteil__c = teilId, Lagerort_Typ__c = 'Zentrallager', Menge__c = 0);
        insert z;
        return z;
    }

    /** Van-Zeile eines Techniker (startet bei 0) — inside runAs(fixtureUser). */
    public static Lagerbestand__c vanRow(Id teilId, Id technikerId) {
        Lagerbestand__c v = new Lagerbestand__c(
            Ersatzteil__c = teilId, Lagerort_Typ__c = 'Techniker_Van',
            Techniker__c = technikerId, Menge__c = 0);
        insert v;
        return v;
    }

    /** Warenannahme-Bewegung ZL +7 —inside runAs(fixtureUser). */
    public static void warenannahme(Id teilId, Id zlRowId, Decimal menge, String grund) {
        insert new Lagerbewegung__c(
            Bewegungstyp__c = 'Warenannahme', Ersatzteil__c = teilId,
            Bestand_Nach__c = zlRowId, Menge__c = menge, Grund__c = grund);
    }

    /** Umlagerung ZL -> Van — inside runAs(fixtureUser). */
    public static void umlagerung(Id teilId, Id vonRowId, Id nachRowId, Decimal menge, String grund) {
        insert new Lagerbewegung__c(
            Bewegungstyp__c = 'Umlagerung', Ersatzteil__c = teilId,
            Bestand_Von__c = vonRowId, Bestand_Nach__c = nachRowId,
            Menge__c = menge, Grund__c = grund);
    }
}
