/**
 * [SCRUM-562] SCRUM562RahmenvertragFlsTest — die Vertraulichkeitsgrenze
 * (Design ADR-5/12/13, PO-Kommentar 25032): Sales-PS sieht ALLES inkl.
 * Editierrecht auf die systemberechneten Kennzahlen (ADR-13); Service-PS
 * sieht nur die EXISTENZ, nicht die kritischen Felder; Fremder ohne
 * Permission Set sieht gar nichts.
 *
 * House-Pattern SCRUM553DemoReservationFlsTest / DemoReservationFlsTest:
 * Standard-User-Profil, PSA nur in @testSetup, runAs + Describe für die
 * Zugriffsaussagen, Negative via nicht-verliehener PS.
 */
@isTest
private class SCRUM562RahmenvertragFlsTest {

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>();
        for (String role : new String[] { 'sales', 'service', 'outsider' }) {
            String uname = 'scr562_fls' + role + '@scr562.example.invalid';
            users.add(new User(ProfileId = p.Id, LastName = 'SCRUM562FlsFixture',
                Alias = 's562f' + role.substring(0, 1) + role.substring(1, 2),
                Email = uname, Username = uname, EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
                TimeZoneSidKey = 'Europe/Berlin'));
        }
        insert users;
        Map<String, Id> roleIds = new Map<String, Id>();
        for (User u : [SELECT Id, Username FROM User
                       WHERE Username LIKE 'scr562_fls%']) {
            roleIds.put(u.Username.substringBetween('scr562_fls', '@'), u.Id);
        }
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet
                                 WHERE Name LIKE 'SCRUM562%']) {
            psIds.put(ps.Name, ps.Id);
        }
        insert new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId = roleIds.get('sales'),
                PermissionSetId = psIds.get('SCRUM562_Rahmenvertraege_Sales')),
            new PermissionSetAssignment(AssigneeId = roleIds.get('service'),
                PermissionSetId = psIds.get('SCRUM562_Rahmenvertraege_Service'))
            // 'outsider' bewusst OHNE PS (negativer Fall, Haus 553)
        };
    }

    private static User fixtureUser(String role) {
        return [SELECT Id FROM User
                WHERE Username = :('scr562_fls' + role + '@scr562.example.invalid') LIMIT 1];
    }

    /** Kritische Felder (ADR-13): für Service UND Fremde unsichtbar. */
    private static final String[] CRITICAL_FIELDS = new String[] {
        'Erreichtes_Volumen_EUR__c', 'Gueltiger_Rabatt_Prozent__c', 'Aktive_Stufe_Nr__c',
        'Fehlbetrag_Bis_Naechste_Stufe_EUR__c', 'Ist_Gefaehrdet__c',
        'Risikowarnung_Gesendet_Am__c', 'Erneuerungserinnerung_Gesendet_Am__c',
        'Vorgaenger_Vertrag__c', 'Erneuerungs_Entscheidung_Von__c',
        'Erneuerungsbegruendung__c'
    };

    // ---------- Positiv: Sales-PS sieht und darf alle Kennzahlen ----------
    @isTest
    static void salesPsSeesAndEditsCriticalFields() {
        User sales = fixtureUser('sales');
        System.runAs(sales) {
            Schema.DescribeSObjectResult d = Rahmenvertrag__c.SObjectType.getDescribe();
            System.assert(d.isAccessible(), 'AC/ADR-13: the Sales PS grants object access.');
            for (String f : CRITICAL_FIELDS) {
                Schema.DescribeFieldResult fr = d.fields.getMap().get(f).getDescribe();
                System.assert(fr.isAccessible(),
                    'ADR-13: Sales sees ' + f + ' (field-level security granted).');
            }
            // ADR-13: die systemberechneten Kennzahlen sind auch EDITIERBAR
            // für Sales/Management (Korrekturrecht bei Datenpflege)
            for (String f : new String[] { 'Erreichtes_Volumen_EUR__c',
                                           'Gueltiger_Rabatt_Prozent__c',
                                           'Fehlbetrag_Bis_Naechste_Stufe_EUR__c' }) {
                Schema.DescribeFieldResult fr = d.fields.getMap().get(f).getDescribe();
                System.assert(fr.isUpdateable(),
                    'ADR-13: Sales may edit ' + f + ' (correction right).');
            }
            // Pflichtfelder sichtbar (object-CRUD-exempt, ADR-12)
            for (String f : new String[] { 'Kunde__c', 'Start_Datum__c', 'Ende_Datum__c',
                                           'Zugesagtes_Volumen_EUR__c' }) {
                Schema.DescribeFieldResult fr = d.fields.getMap().get(f).getDescribe();
                System.assert(fr.isAccessible(), 'Required field visible to Sales: ' + f);
            }
            // Kind-Objekte + Historie für Sales erreichbar
            System.assert(Rahmenvertrag_Stufe__c.SObjectType.getDescribe().isAccessible(),
                'Sales reads the discount levels.');
            System.assert(Rahmenvertrag_Ausnahme__c.SObjectType.getDescribe().isAccessible(),
                'Sales maintains the exclusions.');
            System.assert(Rahmenvertrag_Historie__c.SObjectType.getDescribe().isAccessible(),
                'AC9: Sales reads the change history.');
        }
    }

    // ---------- Negativ: Service-PS sieht Existenz, nicht die Beträge ----------
    @isTest
    static void servicePsSeesExistenceNotAmounts() {
        User service = fixtureUser('service');
        System.runAs(service) {
            Schema.DescribeSObjectResult d = Rahmenvertrag__c.SObjectType.getDescribe();
            System.assert(d.isAccessible(),
                'AC10/ADR-5: Service sees that an agreement EXISTS (object read).');
            // CRITICAL-Felder: unsichtbar (keine FLS-Einträge in der Service-PS)
            for (String f : CRITICAL_FIELDS) {
                Schema.DescribeFieldResult fr = d.fields.getMap().get(f).getDescribe();
                System.assert(!fr.isAccessible(),
                    'AC10: ' + f + ' is INVISIBLE to Service (the whole point of ADR-5).');
            }
            // Pflichtfelder: Plattform-exempt — object-CRUD gibt sie her
            // (Design ADR-12 misst Kunde/Start/Ende als sichtbar;
            // Zugesagtes_Volumen_EUR__c folgt derselben Regel — im
            // Handoff-Kommentar als Abweichung vom Wunsch "keine Beträge"
            // dokumentiert).
            for (String f : new String[] { 'Kunde__c', 'Start_Datum__c', 'Ende_Datum__c',
                                           'Zugesagtes_Volumen_EUR__c' }) {
                Schema.DescribeFieldResult fr = d.fields.getMap().get(f).getDescribe();
                System.assert(fr.isAccessible(),
                    'Platform-required field is visible even to Service: ' + f);
            }
            // Keine Editierechte auf den Vertrag (object allowEdit = false)
            System.assert(!d.isUpdateable(),
                'AC10: Service cannot change the agreement (object edit denied).');
            // Kind-Objekte + Historie: unsichtbar (Service hat keine Zugriffe)
            System.assert(!Rahmenvertrag_Stufe__c.SObjectType.getDescribe().isAccessible(),
                'AC10: Service does not see the discount levels.');
            System.assert(!Rahmenvertrag_Ausnahme__c.SObjectType.getDescribe().isAccessible(),
                'AC10: Service does not see the exclusions.');
            System.assert(!Rahmenvertrag_Historie__c.SObjectType.getDescribe().isAccessible(),
                'AC10: Service does not see the change history.');
        }
    }

    // ---------- Negativ: Fremder ohne PS sieht gar nichts ----------
    @isTest
    static void outsiderWithoutPsCannotSeeAgreements() {
        User outsider = fixtureUser('outsider');
        System.runAs(outsider) {
            System.assert(!Rahmenvertrag__c.SObjectType.getDescribe().isAccessible(),
                'ADR-5 negative: without the Permission Set the object is not reachable '
                + '(house 553 pattern: describe-access is the gate, not the query).');
        }
    }

    // ---------- Realismus: Service-PS-User liest die Existenz per Query ----------
    @isTest
    static void servicePsUserCanQueryContractExistence() {
        User sales = fixtureUser('sales');
        User service = fixtureUser('service');
        Id contractId = null;
        System.runAs(sales) {
            Account a = new Account(Name = 'V562 FLS Service');
            insert a;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = a.Id,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(365),
                Zugesagtes_Volumen_EUR__c = 300000);
            insert v;
            contractId = v.Id;
        }
        System.runAs(service) {
            // OWD public-read-only (ADR-5): der Service-User sieht den
            // Vertrag als Existenz. Bewusst NUR Id: Feld-FLS für Service
            // ist bewusst leer (die kritischen Felder sollen unsichtbar
            // bleiben); Id ist der einzige immer zugriffsfähige Key.
            List<Rahmenvertrag__c> rows = [SELECT Id FROM Rahmenvertrag__c
                                           WHERE Id = :contractId];
            System.assertEquals(1, rows.size(),
                'AC10: Service confirms the agreement exists via a plain query.');
        }
    }
}
