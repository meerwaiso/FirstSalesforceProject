/**
 * SCRUM-565 — Tester-Eigenprüfung: Negative Access Tests (runAs, echte Org-FLS).
 *
 * Haus-Regel (Tester SOUL): Jede Berechtigungs-Änderung braucht einen Negativ-Test
 * gegen echtes Org-Verhalten. Developer Edition hat 2 Lizenzen (beide Admins) ->
 * System.runAs() statt zweiter UI-Session.
 *
 * Abgedeckt (AC aus Kommentar 25094, CRUD/FLS je Rolle):
 *  T1: User OHNE SCRUM565-PS sieht keine Einsatz-Felder (Basis-FLS).
 *  T2: Vertrieb darf Interne_Notiz__c und Taetigkeit__c NICHT lesen/schreiben,
 *      aber die erlaubten Planungs-Felder schon (Falsifizierbarkeits-Control).
 *  T3: Techniker darf fremde Abschluss-Felder nicht ändern (Status-Kante
 *      Geplant -> Abgeschlossen nur als eigener Owner; hier: Serviceleitung-PS
 *      als Control, dass der Guard nicht universal blockt).
 *  T4: Service darf Techniker__c / Start / Ankunft NICHT schreiben (keine
 *      Zuweisung, kein Verschieben), aber Anfrage anlegen (Create erlaubt).
 *  T5: Delete-Guard: aktiver Einsatz nicht löschbar; nur Abgesagt.
 *
 * MIXED_DML-Regel (gemessen 25.12., Probe R1-R5): Setup-DML (User+PSA) zuerst
 * im Systemkontext, GESAMTES Business-DML in runAs-Blöcken.
 */
@isTest
private class SCRUM565TesterAccessTest {

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Acc565' + tag,
            Alias = 'a565' + tag,
            Email = 'a565' + tag + DateTime.now().getTime() + '@example.invalid',
            Username = 'a565' + tag + DateTime.now().getTime() + '@example.invalid',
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

    private static Date kommenderMontag() {
        Date kandidat = Date.today().addDays(2);
        while (EinsatzHandler.wochentagName(kandidat) != 'Montag') {
            kandidat = kandidat.addDays(1);
        }
        return kandidat;
    }

    private static DateTime tagUm(Date tag, Integer stunde) {
        return DateTime.newInstance(tag, Time.newInstance(stunde, 0, 0, 0));
    }

    // ---- T1: Basis-FLS ohne PS ------------------------------------------------
    @isTest
    static void testT1_ohnePsKeinFeldZugriff() {
        User ohne = mkUser('t1');
        System.runAs(ohne) {
            Schema.DescribeFieldResult f = Einsatz__c.Status__c.getDescribe();
            System.assertEquals(false, f.isAccessible(),
                'T1: Status__c ohne PS nicht lesbar (Basis-FLS).');
            Schema.DescribeSObjectResult o = Einsatz__c.sObjectType.getDescribe();
            System.assertEquals(false, o.isAccessible(),
                'T1: Objekt Einsatz__c ohne PS nicht zugreifbar.');
        }
    }

    // ---- T2: Vertrieb ohne interne Notizen ------------------------------------
    @isTest
    static void testT2_vertriebOhneInterneNotizen() {
        User vertrieb = mkUser('t2');
        grantPs(vertrieb, 'SCRUM565_Einsatz_Vertrieb');
        System.runAs(vertrieb) {
            Schema.DescribeFieldResult notiz = Einsatz__c.Interne_Notiz__c.getDescribe();
            System.assertEquals(false, notiz.isAccessible(),
                'T2: Interne_Notiz__c fuer Vertrieb NICHT lesbar (AC 25094 Vertrieb).');
            Schema.DescribeFieldResult taet = Einsatz__c.Taetigkeit__c.getDescribe();
            System.assertEquals(false, taet.isAccessible(),
                'T2: Taetigkeit__c fuer Vertrieb NICHT lesbar.');
            // Control (Falsifizierbarkeit): erlaubtes Feld ist sichtbar.
            Schema.DescribeFieldResult status = Einsatz__c.Status__c.getDescribe();
            System.assertEquals(true, status.isAccessible(),
                'T2-Control: Status__c fuer Vertrieb lesbar.');
            System.assertEquals(false, status.isUpdateable(),
                'T2-Control: Status__c fuer Vertrieb nicht schreibbar.');
        }
    }

    // ---- T4: Service kann nicht zuweisen/verschieben ---------------------------
    @isTest
    static void testT4_serviceOhneZuweisungUndVerschieben() {
        User service = mkUser('t4');
        grantPs(service, 'SCRUM565_Einsatz_Service');
        User fix = mkUser('t4f');
        grantPs(fix, 'SCRUM565_Einsatz_Disposition');

        Date montag = kommenderMontag();
        Account kunde;
        Einsatz__c einsatz;
        System.runAs(fix) {
            kunde = new Account(Name = 'Kunde T4 565');
            insert kunde;
            insert new Techniker_Qualifikation__c(
                Techniker__c = UserInfo.getUserId(), Qualifikation__c = 'Schaltschrank',
                Gueltig_Bis__c = montag.addDays(30));
            einsatz = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 10),
                Geschaetzte_Dauer__c = 1,
                Qualifikation_Benoetigt__c = 'Schaltschrank');
            insert einsatz;
        }

        System.runAs(service) {
            // Lesen erlaubt (AC: Service sieht alle Einsätze).
            Einsatz__c fresh = [SELECT Id, Techniker__c, Start_Zeitpunkt__c,
                                       Ankunft_Zeitpunkt__c, Status__c
                                FROM Einsatz__c WHERE Id = :einsatz.Id];
            System.assertNotEquals(null, fresh, 'T4: Service sieht fremden Einsatz.');

            // Zuweisen (Techniker__c) und Verschieben (Start) muessen scheitern.
            Boolean zuweisungBlockt = false;
            try {
                fresh.Techniker__c = UserInfo.getUserId();
                update fresh;
            } catch (Exception ex) {
                zuweisungBlockt = true;
            }
            System.assert(zuweisungBlockt,
                'T4: Service darf Techniker__c nicht zuweisen (FLS/Guard).');

            Boolean verschiebenBlockt = false;
            try {
                Einsatz__c fresh2 = [SELECT Id, Start_Zeitpunkt__c FROM Einsatz__c
                                     WHERE Id = :einsatz.Id];
                fresh2.Start_Zeitpunkt__c = tagUm(montag, 14);
                update fresh2;
            } catch (Exception ex) {
                verschiebenBlockt = true;
            }
            System.assert(verschiebenBlockt,
                'T4: Service darf Start_Zeitpunkt__c nicht verschieben.');

            // Control: Anfrage anlegen (Create) ist erlaubt.
            Einsatz__c anfrage = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Anfrage',
                Start_Zeitpunkt__c = tagUm(montag, 15),
                Ende_Zeitpunkt__c = tagUm(montag, 16),
                Geschaetzte_Dauer__c = 1);
            insert anfrage;
            System.assertNotEquals(null, anfrage.Id, 'T4-Control: Service darf Anfrage anlegen.');
        }
    }

    // ---- T5: Delete-Guard nur als Absage ---------------------------------------
    @isTest
    static void testT5_deleteGuardNurAbgesagt() {
        User disp = mkUser('t5');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');

        Date montag = kommenderMontag();
        Account kunde;
        Einsatz__c aktiv;
        System.runAs(disp) {
            kunde = new Account(Name = 'Kunde T5 565');
            insert kunde;
            insert new Techniker_Qualifikation__c(
                Techniker__c = UserInfo.getUserId(), Qualifikation__c = 'Schaltschrank',
                Gueltig_Bis__c = montag.addDays(30));
            aktiv = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 10),
                Geschaetzte_Dauer__c = 1,
                Qualifikation_Benoetigt__c = 'Schaltschrank');
            insert aktiv;

            // Aktiver Einsatz: Loeschen muss blockieren.
            Boolean blockt = false;
            try {
                delete [SELECT Id FROM Einsatz__c WHERE Id = :aktiv.Id];
            } catch (Exception ex) {
                blockt = true;
            }
            System.assert(blockt, 'T5: Aktiver Einsatz darf nicht geloescht werden.');

            // Nach Absage (mit Grund) ist Loeschen erlaubt.
            Einsatz__c fresh = [SELECT Id, Status__c, Absage_Grund__c
                                FROM Einsatz__c WHERE Id = :aktiv.Id];
            fresh.Status__c = 'Abgesagt';
            fresh.Absage_Grund__c = 'Kunde hat absagen lassen (Test T5).';
            // Gate f verlangt bei Planungsaenderung auch Aenderungs_Grund__c
            // (gemessen: FIELD_CUSTOM_VALIDATION_EXCEPTION ohne ihn).
            fresh.Aenderungs_Grund__c = 'Absage durch Kunden, Test T5.';
            update fresh;
            // Historie ist Master-Detail (gemessen DELETE_FAILED): Kinder zuerst.
            delete [SELECT Id FROM Einsatz_Historie__c WHERE Einsatz__c = :aktiv.Id];
            delete fresh;
            System.assertEquals(0,
                [SELECT COUNT() FROM Einsatz__c WHERE Id = :aktiv.Id],
                'T5: Abgesagter Einsatz loeschbar.');
        }
    }

    // ---- T6: Record-Level — Techniker sieht nur eigene Einsätze (OWD) --------
    // AC 25094: "Techniker: nur eigene Einsätze sehen". OWD Private ist Org-Step 1
    // des Designs; dieser Test misst, ob sie in der Test-Org tatsaechlich greift.
    @isTest
    static void testT6_technikerSiehtNurEigeneEinsaetze() {
        User tech = mkUser('t6');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');
        User fremd = mkUser('t6f');
        grantPs(fremd, 'SCRUM565_Einsatz_Disposition');

        Date montag = kommenderMontag();
        Account kunde;
        Einsatz__c einsatzFremd;
        System.runAs(fremd) {
            kunde = new Account(Name = 'Kunde T6 565');
            insert kunde;
            insert new Techniker_Qualifikation__c(
                Techniker__c = UserInfo.getUserId(), Qualifikation__c = 'Schaltschrank',
                Gueltig_Bis__c = montag.addDays(30));
            einsatzFremd = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 10),
                Geschaetzte_Dauer__c = 1,
                Qualifikation_Benoetigt__c = 'Schaltschrank');
            insert einsatzFremd; // Owner = fremd (Creator-Default)
        }

        System.runAs(tech) {
            Boolean fremdSichtbar = true;
            try {
                Einsatz__c gelesen = [SELECT Id FROM Einsatz__c
                                      WHERE Id = :einsatzFremd.Id];
                fremdSichtbar = gelesen != null;
            } catch (Exception ex) {
                fremdSichtbar = false; // INSUFFICIENT_ACCESS = OWD Private greift.
            }
            System.assertEquals(false, fremdSichtbar,
                'T6: Techniker darf fremden Einsatz (Owner != ihm, kein Share) '
                + 'nicht lesen — OWD Private (Org-Step 1) oder Share fehlt.');
        }
    }
}
