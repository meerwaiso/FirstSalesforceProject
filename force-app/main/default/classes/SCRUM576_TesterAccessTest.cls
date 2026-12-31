/**
 * [SCRUM-576] Tester-Ergaenzung zur Developer-Suite (SCRUM576_CancellationFeeTest).
 *
 * Pruefframe Architect (Jira 25231): Negativ-Zugriffstest gegen einen
 * eingeschraenkten Nutzer -- Haus-Regel: kein Done ohne; Betraege laut
 * Ruling 25224 fuer Viewer sichtbar, fuer Nicht-PS-Inhaber nicht.
 *
 * Describe-basiert (Haus-575-Messung: runAs enforcet im Test-Kontext keine
 * Object-Permissions fuer SOQL/DML -- Describe ist die verlaessliche Probe).
 * Die Developer-Suite hat testFls_viewerBetraege_undNegativUser; diese
 * Klasse prueft zusaetzlich die GANZE Feldgrenze des Viewer-Sets gegen
 * die PS-XML (Policy-Snapshot- und Waiver-Felder abwesend, Substitute-Link editierbar)
 * und das Management-Set (Policy Create/Edit).
 *
 * Struktur: nur Setup-DML (User/PSA), keine Business-DML -> kein
 * MIXED_DML-Risiko (Regel gemessen: beide Richtungen verboten ausserhalb
 * runAs; hier laeuft gar kein Non-Setup-DML).
 *
 * @author tester-agent
 * @date 2026-12-31
 */
@isTest
private class SCRUM576_TesterAccessTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Fee576T' + tag,
            Alias = ('t576' + tag).length() > 8 ? ('t576' + tag).substring(0, 8) : ('t576' + tag),
            Email = 't576' + tag + stamp + '@example.invalid',
            Username = 't576' + tag + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u;
        return u;
    }

    private static void grantPs(User u, String psName) {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    // ---- 1. Nicht-PS-Inhaber: beide Objekte unsichtbar -------------------
    @isTest
    static void testOhnePs_feeUndPolicy_unsichtbar() {
        User neg = mkUser('neg'); // ohne beide 576-PS
        System.runAs(neg) {
            System.assertEquals(false, Cancellation_Fee__c.sObjectType.getDescribe().isAccessible(),
                'Fee-Objekt ohne PS unsichtbar (Ruling 25224: Trainer/allgemeine Staff sehen keine Betraege)');
            System.assertEquals(false, Training_Fee_Policy__c.sObjectType.getDescribe().isAccessible(),
                'Policy-Objekt ohne PS unsichtbar');
        }
    }

    // ---- 2. Viewer: Betraege JA, Policy/Waiver-Felder NEIN; Mgmt: alles --
    @isTest
    static void testViewer_undManagement_feldgrenzen() {
        User viewer = mkUser('view');   // nur 576 Viewer (Kontoteam-Persona)
        User staffV = mkUser('staffv'); // 575 Staff + 576 Viewer (Buchungs-Staff-Persona)
        User mgmt = mkUser('mgmt');
        grantPs(viewer, 'SCRUM576_Fee_Viewer');
        grantPs(staffV, 'SCRUM575_Booking_Staff');
        grantPs(staffV, 'SCRUM576_Fee_Viewer');
        grantPs(mgmt, 'SCRUM576_Fee_Management');

        System.runAs(viewer) {
            System.assertEquals(true, Cancellation_Fee__c.sObjectType.getDescribe().isAccessible(),
                'Viewer: Fee-Objekt lesbar');
            System.assertEquals(false, Cancellation_Fee__c.sObjectType.getDescribe().isCreateable(),
                'Viewer: kein Create (Fee-Anlage ist System-Pfad)');
            // Ruling 25224: Betraege FLIPPED IN -- sichtbar fuer Konversationstraeger
            System.assertEquals(true, Cancellation_Fee__c.Fee_Amount__c.getDescribe().isAccessible(),
                'Ruling 25224: Fee_Amount__c fuer Viewer sichtbar');
            System.assertEquals(true, Cancellation_Fee__c.Base_Price__c.getDescribe().isAccessible(),
                'Ruling 25224: Base_Price__c fuer Viewer sichtbar');
            // Betraege NICHT editierbar (Field-FLS greift trotz Object-Edit)
            System.assertEquals(false, Cancellation_Fee__c.Fee_Amount__c.getDescribe().isUpdateable(),
                'Viewer: Betrag nicht editierbar');
            // Policy-/Waiver-Begruendung bleibt Management-only (Design: bewusst abwesend)
            System.assertEquals(false, Cancellation_Fee__c.Policy_Free_Threshold__c.getDescribe().isAccessible(),
                'Policy-Snapshot-Feld fuer Viewer unsichtbar');
            System.assertEquals(false, Cancellation_Fee__c.Waiver_Reason__c.getDescribe().isAccessible(),
                'Waiver-Grund fuer Viewer unsichtbar');
            System.assertEquals(false, Cancellation_Fee__c.Waiver_Manager__c.getDescribe().isAccessible(),
                'Waiver-Manager fuer Viewer unsichtbar');
            // Policy-Objekt: Viewer hat KEINEN Zugang
            System.assertEquals(false, Training_Fee_Policy__c.sObjectType.getDescribe().isAccessible(),
                'Policy-Objekt fuer Viewer unsichtbar');
            // Substitute-Link (Lookup auf Booking__c): ohne 575-PS ist das Zielobjekt
            // unsichtbar -- Plattform-Verhalten fuer Lookups auf inaccessible Objekte
            // (gemessen, vgl. Staff-Persona unten). Nicht ein PS-Defekt: die PS hat
            // den Eintrag (Org==Branch per Retrieve-Diff bestaetigt).
            System.assertEquals(false, Cancellation_Fee__c.Substitute_Booking__c.getDescribe().isAccessible(),
                'Viewer ohne 575-PS: Substitute-Link unsichtbar (Lookup-Ziel inaccessible)');
        }

        // Staff-Persona (Ruling 25224: Buchungs-Staff + Account-Team): mit 575-PS
        // ist das Lookup-Ziel sichtbar, der Audit-Link editierbar (Design-Zweck).
        System.runAs(staffV) {
            System.assertEquals(true, Cancellation_Fee__c.Substitute_Booking__c.getDescribe().isAccessible(),
                'Staff (575+576): Substitute-Link sichtbar');
            System.assertEquals(true, Cancellation_Fee__c.Substitute_Booking__c.getDescribe().isUpdateable(),
                'Staff: Substitute-Link editierbar (Audit-Link)');
            System.assertEquals(true, Cancellation_Fee__c.Fee_Amount__c.getDescribe().isAccessible(),
                'Staff: Betraege sichtbar (Ruling 25224)');
            System.assertEquals(false, Cancellation_Fee__c.Policy_Free_Threshold__c.getDescribe().isAccessible(),
                'Staff: Policy-Felder bleiben verborgen');
        }

        System.runAs(mgmt) {
            System.assertEquals(true, Cancellation_Fee__c.sObjectType.getDescribe().isAccessible(),
                'Management: Fee lesbar');
            System.assertEquals(true, Cancellation_Fee__c.sObjectType.getDescribe().isUpdateable(),
                'Management: Fee editierbar (Waiver-Pflege)');
            System.assertEquals(false, Cancellation_Fee__c.sObjectType.getDescribe().isCreateable(),
                'Management: kein Create auf Fee (System-Pfad, minimal gehalten)');
            System.assertEquals(true, Cancellation_Fee__c.Fee_Amount__c.getDescribe().isAccessible(),
                'Management: Betraege sichtbar');
            System.assertEquals(true, Training_Fee_Policy__c.sObjectType.getDescribe().isAccessible(),
                'Management: Policy lesbar');
            System.assertEquals(true, Training_Fee_Policy__c.sObjectType.getDescribe().isCreateable(),
                'Management: Policy anlegbar (Singleton-Seeding)');
            System.assertEquals(true, Training_Fee_Policy__c.sObjectType.getDescribe().isUpdateable(),
                'Management: Policy editierbar (Parameterpflege)');
        }
    }
}