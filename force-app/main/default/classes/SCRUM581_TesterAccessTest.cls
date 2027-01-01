/**
 * [SCRUM-581] Tester-Ergaenzung: AC5-Gate unabhaengig (eigene User,
 * keine Org-Fixtur noetig fuer den Gate-Pfad). runAs ist nur im
 * Test-Kontext zulaessig (TypeException in Anonymous gemessen, 580).
 *
 * Pfade:
 * - User OHNE PS SCRUM581_Management_Report -> NO_ACCESS.
 * - User MIT PS -> Gate passiert (status != NO_ACCESS).
 * Live-Gegenstueck: CLI hat die PS (PSA-Readback 25281) und bekommt
 * OK in tests/e2e/scr581-e2e-run.apex.
 *
 * Nur Setup-DML (User/PSA) + Controller-Queries, keine Business-DML
 * -> kein MIXED_DML-Risiko.
 *
 * @author tester-agent
 * @date 2027-01-01
 */
@isTest
private class SCRUM581_TesterAccessTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'C581T' + tag,
            Alias = ('c581' + tag).length() > 8 ? ('c581' + tag).substring(0, 8) : ('c581' + tag),
            Email = 'c581' + tag + stamp + '@example.invalid',
            Username = 'c581' + tag + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u;
        return u;
    }

    @isTest
    static void testAc5_gateOhneUndMitPs() {
        User ohnePs = mkUser('n1');
        User mitPs = mkUser('m1');
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM581_Management_Report' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = mitPs.Id, PermissionSetId = ps.Id);

        System.runAs(ohnePs) {
            TrainingReportController.ReportData r =
                TrainingReportController.getReport('2027-02');
            System.assertEquals('NO_ACCESS', r.status,
                'AC5: User ohne PS SCRUM581_Management_Report wird verweigert');
        }
        System.runAs(mitPs) {
            TrainingReportController.ReportData r =
                TrainingReportController.getReport('2027-02');
            System.assertNotEquals('NO_ACCESS', r.status,
                'AC5: User MIT PS passiert das Gate');
        }
    }
}