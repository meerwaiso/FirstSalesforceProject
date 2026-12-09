/**
 * [SCRUM-520] Negative-Access-Test (Haus-Pattern SCRUM-451TesterFlsNegativeTest /
 * SCRUM-464DrittpartyFlsTest / SCRUM-467OfferFlsTest): ein User OHNE den
 * Renewal-Permission-Sets sieht und editiert die vier neuen Felder NICHT.
 *
 * Assert über getDescribe().isAccessible()/isUpdateable() unter runAs — NICHT
 * über try/catch-SOQL-Probes (Befund 430/470: eine Probe, die unter der
 * Hypothese nie fehlschlagen kann, ist kein Beweis; ein Describe-Assert kann
 * falsifizieren).
 *
 * Gemessen vor diesem Test (Test-Org, scripts/fls-check.sh-Logik): die vier
 * Renewal-Felder werden von SCRUM520_Renewal_Rep/_Manager/_Write und von
 * SCRUM520_TestObjectAccess (nennt sie bewusst NICHT) granted — das Negative
 * hält also, weil kein Profil und kein testlokales Set die Felder gewährt
 * (ein Permission Set kann nur grants, nie revoke).
 *
 * Mixed-DML-Hausregel (SCRUM-442): User + PSA sind System-Kontext-Setup-DML
 * und entstehen STRIKT VOR der Business-DML; alles Feldberührende läuft
 * unter DEMSELBEN runAs-User.
 *
 * @author developer-agent
 * @date 2026-12-09
 */
@isTest
private class SCRUM520RenewalFlsTest {

    private static Integer n = 0;

    private static User mkUser(String tag, String[] psNames) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(System.now().getTime());
        String t = tag.replace(' ', '').replace('-', '');
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Scr520Fls',
            Alias = 'scr520',
            Email = 'scr520fls_' + t + '_' + stamp + '_' + (n++) + '@example.invalid',
            Username = 'scr520fls_' + t + '_' + stamp + '_' + (n++) + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;
        for (String psName : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            System.assert(ps != null, 'precondition: Permission Set ' + psName + ' ist deployed');
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    // Negativ: nur TestObjectAccess (nennt KEIN Renewal-Feld) -> alle vier
    // Felder weder accessible noch updateable.
    @isTest
    static void negative_userWithoutRenewalPs_cannotSeeFields() {
        User u = mkUser('neg', new String[] { 'SCRUM520_TestObjectAccess' });
        System.runAs(u) {
            Schema.DescribeSObjectResult d = Schema.sObjectType.Opportunity;
            Map<String, Schema.DescribeFieldResult> fields = d.fieldsMap;
            for (String fname : new String[] {
                    'Contract_End_Date__c', 'Renewal_Source__c',
                    'Is_Renewal__c', 'Renewal_Due_90D__c' }) {
                System.assert(fields.containsKey(fname),
                    'Precondition: Feld ' + fname + ' existiert auf Opportunity');
                System.assertEquals(false, fields.get(fname).isAccessible(),
                    'FLS-negativ: ' + fname + ' ist für einen User ohne Renewal-PS nicht accessible');
                System.assertEquals(false, fields.get(fname).isUpdateable(),
                    'FLS-negativ: ' + fname + ' ist für einen User ohne Renewal-PS nicht updateable');
            }
        }
    }

    // Positiv-Gegenstück (falsifiziert das Negativ): ein User MIT Rep+Write-PS
    // sieht die Felder und darf das Datum editieren — dieselben Describe-Aufrufe,
    // andere Erwartung. Ohne diesen Block könnte der Negativ-Test auch bei
    // fehlender Feldexistenz „bestehen".
    @isTest
    static void positive_userWithRepAndWritePs_seesAndEditsDate() {
        User u = mkUser('pos', new String[] {
            'SCRUM520_TestObjectAccess', 'SCRUM520_Renewal_Rep', 'SCRUM520_Renewal_Write' });
        System.runAs(u) {
            Map<String, Schema.DescribeFieldResult> fields =
                Schema.sObjectType.Opportunity.fieldsMap;
            System.assertEquals(true, fields.get('Contract_End_Date__c').isAccessible(),
                'FLS-positiv: Rep+Write sehen das Vertragsende');
            System.assertEquals(true, fields.get('Contract_End_Date__c').isUpdateable(),
                'FLS-positiv: Rep darf das Vertragsende editieren');
            System.assertEquals(true, fields.get('Is_Renewal__c').isAccessible(),
                'FLS-positiv: Write sieht den Renewal-Indikator');
            System.assertEquals(true, fields.get('Is_Renewal__c').isUpdateable(),
                'FLS-positiv: Write darf den Renewal-Indikator schreiben (B11)');
            System.assertEquals(true, fields.get('Renewal_Source__c').isUpdateable(),
                'FLS-positiv: Write darf die Renewal-Quelle schreiben (B11)');
            // Formula-Checkbox: sichtbar, aber nie editierbar — auch für Write.
            System.assertEquals(true, fields.get('Renewal_Due_90D__c').isAccessible(),
                'FLS-positiv: Gate-Feld ist sichtbar');
            System.assertEquals(false, fields.get('Renewal_Due_90D__c').isUpdateable(),
                'FLS-positiv: Formula-Feld ist nie updateable');
        }
    }
}