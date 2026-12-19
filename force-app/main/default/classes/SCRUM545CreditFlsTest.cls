/**
 * [SCRUM-545] SCRUM545CreditFlsTest — FLS-Enforcement der sechs Kredit-Felder (AC5, Test-Plan T1).
 *
 * Haus-Modell SCRUM544FlsNegativTest / SCRUM509DiscountFlsTest:
 *   - Describe-Schicht (isAccessible/isUpdateable) unter System.runAs — runAs berechnet
 *     die Flags aus den realen Rechten des Users (Profil + PSA), nicht aus Metadaten.
 *     SELECT-basierte FLS-Pruefung ist in dieser Org unzuverlässig (Befund Haus-Design T1).
 *   - User+PSA-Insert = Setup-DML im System-Kontext vor der Business-Pruefung
 *     (MIXED-DML-Hauslehre SCRUM-442/449): ein User kann sich kein PSA selbst erteilen.
 *   - Falsifizierbar in beide Richtungen:
 *       Gewaehrt ein Profil die neuen Felder automatisch, schlaegt der Negativ-Teil FEHL
 *       (Befund an PO/User — Profile bleiben unverändert, Hausregel).
 *       Traegt dem Ziel-User das PS nicht zu, schlaegt der Positiv-Teil FEHL.
 *
 * Abgedeckt:
 *   Negativ: Standard-User OHNE PS -> alle sechs Felder isAccessible()==false.
 *   Sales:   SCRUM545_Sales_Credit_Read -> alle sechs lesbar, KEINES editierbar (AC5:
 *            auch das Freigekennzeichen schreibgeschuetzt).
 *   Finance: SCRUM545_Finance_Credit -> die vier Edit-Felder editierbar,
 *            die beiden Formelfelder read-only.
 */
@isTest
private class SCRUM545CreditFlsTest {

    private static final List<Schema.SObjectField> ALL_SIX = new List<Schema.SObjectField>{
        Account.Credit_Limit__c,
        Account.Outstanding_Balance__c,
        Opportunity.Credit_Approved__c,
        Opportunity.Credit_Approved_Amount__c,
        Opportunity.Available_Credit_Display__c,
        Opportunity.Credit_Difference__c
    };

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String ts = String.valueOf(DateTime.now().getTime());
        return new User(
            ProfileId = p.Id,
            LastName = 'SCRUM545FLS',
            Alias = tag.length() > 8 ? tag.substring(0, 8) : tag,
            Email = tag + ts + '@scr545fls.example.invalid',
            Username = tag + ts + '@scr545fls.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'
        );
    }

    private static User mkUserWithPS(String tag, String psName) {
        User u = mkUser(tag);
        insert u;
        Id psId = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1].Id;
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psId);
        return u;
    }

    // ---- Negativ: ohne PS sind die Kredit-Felder unsichtbar (AC5-Prämisse) ----
    @isTest
    static void withoutPS_allSixFieldsInvisible() {
        User u = mkUser('s545off');
        insert u;
        // Precondition: Objektzugriff besteht — sonst bestünden die Feld-Asserts
        // für den falschen Grund (Haus SCRUM449/416).
        System.runAs(u) {
            System.assertEquals(true, Account.SObjectType.getDescribe().isAccessible(),
                'Precondition: Standard-Profil hat Account-Objektzugriff.');
            System.assertEquals(true, Opportunity.SObjectType.getDescribe().isAccessible(),
                'Precondition: Standard-Profil hat Opportunity-Objektzugriff.');
        }
        System.runAs(u) {
            for (Schema.SObjectField f : ALL_SIX) {
                System.assertEquals(false, f.getDescribe().isAccessible(),
                    'AC5: without a credit PS the field ' + f + ' must be invisible.');
            }
        }
    }

    // ---- Sales-PS: alle sechs lesbar, keins editierbar (AC5) ----
    @isTest
    static void salesPS_allReadable_noneEditable() {
        User u = mkUserWithPS('s545sal', 'SCRUM545_Sales_Credit_Read');
        System.runAs(u) {
            for (Schema.SObjectField f : ALL_SIX) {
                System.assertEquals(true, f.getDescribe().isAccessible(),
                    'AC5: the Sales PS must grant read on ' + f + '.');
                System.assertEquals(false, f.getDescribe().isUpdateable(),
                    'AC5: the Sales PS must NOT grant edit on ' + f + ' (read-only, auch Kennzeichen).');
            }
        }
    }

    // ---- Finance-PS: vier Edit-Felder editierbar, Formelfelder read-only ----
    @isTest
    static void financePS_fourEditable_formulasReadOnly() {
        User u = mkUserWithPS('s545fin', 'SCRUM545_Finance_Credit');
        List<Schema.SObjectField> editable = new List<Schema.SObjectField>{
            Account.Credit_Limit__c,
            Account.Outstanding_Balance__c,
            Opportunity.Credit_Approved__c,
            Opportunity.Credit_Approved_Amount__c
        };
        List<Schema.SObjectField> formulas = new List<Schema.SObjectField>{
            Opportunity.Available_Credit_Display__c,
            Opportunity.Credit_Difference__c
        };
        System.runAs(u) {
            for (Schema.SObjectField f : editable) {
                System.assertEquals(true, f.getDescribe().isAccessible(),
                    'Finance: read on ' + f + '.');
                System.assertEquals(true, f.getDescribe().isUpdateable(),
                    'Finance: edit on ' + f + ' (Kreditwerte pflegen, Freigabe setzen, Trigger-Write-Pfad Haus 459).');
            }
            for (Schema.SObjectField f : formulas) {
                System.assertEquals(true, f.getDescribe().isAccessible(),
                    'Finance: read on formula ' + f + '.');
                System.assertEquals(false, f.getDescribe().isUpdateable(),
                    'Finance: formula fields are never editable (' + f + ').');
            }
        }
    }
}