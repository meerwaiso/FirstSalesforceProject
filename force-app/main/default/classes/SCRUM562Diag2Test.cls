/**
 * [SCRUM-562] TEMPORARY DIAGNOSTIC 2 — Stufe-Insert als Fixture-User stirbt
 * an 'fields being inaccessible' (Lauf 707WU00001ceGsT, Zeile 110). Diese
 * Diag isoliert: welches Feld, welche Schicht (Trigger vs. DML), Cause-Kette.
 * Wird nach dem Lauf entfernt.
 */
@isTest
private class SCRUM562Diag2Test {

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uname = 'scr562_diag2rep@scr562.example.invalid';
        User rep = new User(ProfileId = p.Id, LastName = 'SCRUM562Diag2', Alias = 's562d2',
            Email = uname, Username = uname, EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin');
        insert rep;
        PermissionSet ps = [SELECT Id FROM PermissionSet
                            WHERE Name = 'SCRUM562_Rahmenvertraege_Sales' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = rep.Id, PermissionSetId = ps.Id);
    }

    @isTest
    static void diagStufeInsert() {
        User rep = [SELECT Id FROM User
                    WHERE Username = 'scr562_diag2rep@scr562.example.invalid' LIMIT 1];
        String report = '';
        Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Diag2');
            insert a;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = a.Id,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(300),
                Zugesagtes_Volumen_EUR__c = 100000);
            insert v;
            contractId = v.Id;
            report += 'contract-insert=OK; ';
            // Stufe-Insert mit vollem Feldsaatz — Fehler einfangen
            try {
                insert new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 1,
                                                  Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5);
                report += 'stufe-insert=OK; ';
            } catch (DmlException e) {
                report += 'stufe-insert=FAIL msg=[' + e.getMessage() + '] ';
                for (Integer i = 0; i < e.getDmlErrors().size(); i++) {
                    report += 'dmlErr[' + i + ']=[' + e.getDmlErrors()[i] + '] ';
                }
                report += 'cause=[' + (e.getCause() == null ? 'null' : e.getCause().getTypeName()
                            + ': ' + e.getCause().getMessage()) + '] ';
            }
        }
        System.assert(false, 'DIAG2: ' + report);
    }
}
