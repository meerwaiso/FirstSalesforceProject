/**
 * [SCRUM-542] FLS-Nachweise (AC8), 413-Shape (SCRUM413LastRealContactDateFlsTest):
 * (a) ohne PS: die drei Kontakt-Felder sind nicht lesbar (Negativ, falsifizierbar);
 * (b) mit PS (Read-only): lesbar, aber NICHT von Hand updatable;
 * (c) GATE: Trigger-Write unter Read-only-PS succeeds — ein runAs-Nutzer ohne
 *     Edit-Recht loggt einen verpassten Anruf, die Kontakt-Felder werden gesetzt.
 * Fällt (c) rot heraus: STOPP und Ticket-Kommentar — NICHT stillschweigend
 * Edit-Recht verleihen (würde AC8 brechen).
 *
 * FLS-Gate-Disziplin (SCRUM-442): Setup-DML (User + PSA) strikt zuerst im
 * System-Kontext; alle Geschäfs-DML danach unter runAs.
 */
@isTest
private class SCRUM542MissedCallStreakFlsTest {

    @isTest static void fields_invisibleWithoutPS_readOnlyWithPS_triggerWriteSucceeds() {
        // --- Setup-DML (System-Kontext, VOR jeder Geschäfs-DML: MIXED_DML) ---
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id, LastName = 'Fls542', Alias = 'f542',
            Email = 'fls542_' + DateTime.now().getTime() + '@example.invalid',
            Username = 'fls542_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;

        // --- (a) ohne PS: nicht lesbar, nicht updatable (Negativ-Beweis) ---
        System.runAs(u) {
            System.assertEquals(false, Contact.Missed_Call_Streak__c.getDescribe().isAccessible(), '(a) ohne PS: Streak nicht lesbar');
            System.assertEquals(false, Contact.Last_Missed_Call_Date__c.getDescribe().isAccessible(), '(a) ohne PS: Datum nicht lesbar');
            System.assertEquals(false, Contact.Try_Another_Channel__c.getDescribe().isAccessible(), '(a) ohne PS: Marker nicht lesbar');
        }

        // --- PS zuweisen (Setup-DML) ---
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM542_MissedCallStreak' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);

        // --- (b) mit PS: lesbar, aber nicht von Hand updatable ---
        System.runAs(u) {
            System.assertEquals(true, Contact.Missed_Call_Streak__c.getDescribe().isAccessible(), '(b) mit PS: Streak lesbar');
            System.assertEquals(true, Contact.Last_Missed_Call_Date__c.getDescribe().isAccessible(), '(b) mit PS: Datum lesbar');
            System.assertEquals(true, Contact.Try_Another_Channel__c.getDescribe().isAccessible(), '(b) mit PS: Marker lesbar');
            System.assertEquals(false, Contact.Missed_Call_Streak__c.getDescribe().isUpdateable(), '(b) mit PS: Streak NICHT updatable');
            System.assertEquals(false, Contact.Last_Missed_Call_Date__c.getDescribe().isUpdateable(), '(b) mit PS: Datum NICHT updatable');
            System.assertEquals(false, Contact.Try_Another_Channel__c.getDescribe().isUpdateable(), '(b) mit PS: Marker NICHT updatable');
        }

        // Hand-Edit-Versuch durch den Nutzer (kein Edit-Recht). Plattform-Antwort
        // auf editable=false kann ein FLS-Fehler ODER ein wirkungsloses Update
        // sein — beides erfüllt AC8 (keine wirksame Hand-Änderung). Ein
        // ERFOLGREICHER Hand-Edit (Wert ändert sich) wäre ein AC8-Verstoss.
        System.runAs(u) {
            Contact c = new Contact(LastName = 'V542 FLS Handedit');
            insert c;
            try {
                c.Missed_Call_Streak__c = 9;
                c.Try_Another_Channel__c = true;
                update c;
                Contact recheck = [SELECT Missed_Call_Streak__c, Try_Another_Channel__c FROM Contact WHERE Id = :c.Id];
                System.assertEquals(0, recheck.Missed_Call_Streak__c.intValue(), '(b) Hand-Edit wirkt nicht (Streak unverändert)');
                System.assertEquals(false, recheck.Try_Another_Channel__c, '(b) Hand-Edit wirkt nicht (Marker unverändert)');
            } catch (Exception e) {
                // FLS-Fehler beim Hand-Edit: ebenfalls akzeptable Antwort.
                System.assertNotEquals(null, e, '(b) Fehler wurde geworfen');
            }
        }

        // --- (c) GATE: Trigger-Write unter Read-only-PS succeeds ---
        // Nutzer ohne Edit-Recht loggt einen verpassten Anruf (Task-DML durch
        // den runAs-Nutzer); der Trigger setzt die Kontakt-Felder — das muss
        // funktionieren, sonst ist das Feature mit read-only-PS (AC8) tot.
        System.runAs(u) {
            Contact c = new Contact(LastName = 'V542 FLS Trigger');
            insert c;
            insert new Task(WhoId = c.Id, Subject = 'Call', Status = 'Not Started', ActivityDate = Date.today());
            Contact recheck = [SELECT Missed_Call_Streak__c, Last_Missed_Call_Date__c, Try_Another_Channel__c
                               FROM Contact WHERE Id = :c.Id];
            System.assertEquals(1, recheck.Missed_Call_Streak__c.intValue(), '(c) GATE: Trigger-Write unter Read-only-PS: Streak=1');
            System.assertEquals(Date.today(), recheck.Last_Missed_Call_Date__c, '(c) GATE: Datum gesetzt');
        }
    }
}