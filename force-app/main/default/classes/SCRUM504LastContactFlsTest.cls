/**
 * [SCRUM-504] FLS: Negativ- + Positivnachweis (Haus-Vorlage SCRUM-413-FlsTest).
 *
 * Fallenregel (SCRUM-430/470): Negativ-Probe ueber Describe-Flags, NIEMALS ueber
 * try/catch-SOQL und niemals System.assert(false) in einem try, dessen catch einen
 * Flag setzt — ein unsichtbares Feld wirft keinen Fehler, esfaellt still aus der
 * Query raus, und der Test wuerde gruen sein obwohl nichts geprueft wurde.
 *
 * Zwei Nutzer: ohne PS (alle vier Felder unsichtbar) und mit NUR der Read-PS
 * (sichtbar, aber nicht editierbar — die Edit-Variante _System wird hier bewusst
 * NICHT zugewiesen).
 */
@isTest
private class SCRUM504LastContactFlsTest {

    private static Integer n = 0;

    private static User userWithPS(String psName) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Fls504',
            Alias = 'f504',
            Email = 'fls504_' + stamp + '_' + (n++) + '@example.invalid',
            Username = 'fls504_' + stamp + '_' + (n++) + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;
        if (psName != null) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    @isTest
    static void fields_invisibleWithoutPermissionSet() {
        User u = userWithPS(null);
        System.runAs(u) {
            System.assertEquals(false, Account.Last_Contact_Date__c.getDescribe().isAccessible(),
                'Ohne PS: Last_Contact_Date__c nicht lesbar');
            System.assertEquals(false, Account.Last_Contact_Channel__c.getDescribe().isAccessible(),
                'Ohne PS: Last_Contact_Channel__c nicht lesbar');
            System.assertEquals(false, Account.Last_Contact_By__c.getDescribe().isAccessible(),
                'Ohne PS: Last_Contact_By__c nicht lesbar');
            System.assertEquals(false, Account.Is_Inactive__c.getDescribe().isAccessible(),
                'Ohne PS: Is_Inactive__c nicht lesbar');
        }
    }

    @isTest
    static void fields_visibleReadOnlyWithSCRUM504PS() {
        User u = userWithPS('SCRUM504_LastContact');
        System.runAs(u) {
            System.assertEquals(true, Account.Last_Contact_Date__c.getDescribe().isAccessible(),
                'Mit Read-PS: Datum lesbar');
            System.assertEquals(false, Account.Last_Contact_Date__c.getDescribe().isUpdateable(),
                'Mit Read-PS: Datum NICHT editierbar');
            System.assertEquals(true, Account.Last_Contact_Channel__c.getDescribe().isAccessible(),
                'Mit Read-PS: Kanal lesbar');
            System.assertEquals(false, Account.Last_Contact_Channel__c.getDescribe().isUpdateable(),
                'Mit Read-PS: Kanal NICHT editierbar');
            System.assertEquals(true, Account.Last_Contact_By__c.getDescribe().isAccessible(),
                'Mit Read-PS: von lesbar');
            System.assertEquals(false, Account.Last_Contact_By__c.getDescribe().isUpdateable(),
                'Mit Read-PS: von NICHT editierbar');
            System.assertEquals(true, Account.Is_Inactive__c.getDescribe().isAccessible(),
                'Mit Read-PS: Inaktiv-Marker lesbar');
            System.assertEquals(false, Account.Is_Inactive__c.getDescribe().isUpdateable(),
                'Mit Read-PS: Inaktiv-Marker NICHT editierbar');
        }
    }
}
