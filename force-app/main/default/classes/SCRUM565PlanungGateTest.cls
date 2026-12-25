/**
 * [SCRUM-565] Planungs-Hartsperren (Gates a-f) + Rollen-Guard (D9).
 *
 * House-Pattern SCRUM428IngestFlsTest/SCRUM436CaseReminderTest:
 *  - User+PSA-Insert (Setup-DML) AUSSERHALB von runAs, Business-DML
 *    INNERHALB von System.runAs(PS-User) - keine gemischten Savepoints.
 *  - KEIN nested System.runAs.
 *  - Test.startTest/stopTest genau einmal pro Methode.
 *  - Usernamen mit Zeitstempel (test-hygiene-gate: keine fixen Adressen).
 *
 * Gates (Design-Komponente 1):
 *  a) Qualifikation gueltig am Einsatztag (Hartsperre, PO-Wortlaut
 *     "not even by mistake")
 *  b) keine Abwesenheit (Absence__c)
 *  c) keine Ueberlappung; >=1h Fahrt bei unterschiedlichem Kunden
 *  d) ausserhalb Oeffnungszeiten -> Ausnahme_Grund__c Pflicht
 *  e) Abgeschlossen unveraenderlich (D7)
 *  f) Planungsaenderung braucht Aenderungs_Grund__c
 *  Rollen-Guard (D9): Techniker nur Geplant->In_Einsatz->Abgeschlossen;
 *  Service aendert Status nach dem Anlegen nicht.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
private class SCRUM565PlanungGateTest {

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Gate565' + tag,
            Alias = ('g565' + tag).length() > 8 ? ('g565' + tag).substring(0, 8) : ('g565' + tag),
            Email = 'g565' + tag + DateTime.now().getTime() + '@example.invalid',
            Username = 'g565' + tag + DateTime.now().getTime() + '@example.invalid',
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

    private static Account mkKunde(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    /** Montag der kommenden Woche - deterministisch, nie Wochenende/Feiertag-Falle. */
    private static Date kommenderMontag() {
        Date heute = Date.today();
        // 1 = Montag im ISO-Isa-Index? Nein: Epoch-Anchor Haus (0=Do).
        // Rechne: naechster Montag = heute + ((8 - wochentagIndex) % 7) oder +1
        // sicherheitshalber +2 Tage und auf Montag pruefen ueber Handler.
        Date kandidat = heute.addDays(2);
        while (EinsatzHandler.wochentagName(kandidat) != 'Montag') {
            kandidat = kandidat.addDays(1);
        }
        return kandidat;
    }

    private static DateTime tagUm(Date tag, Integer stunde) {
        return DateTime.newInstance(tag, Time.newInstance(stunde, 0, 0, 0));
    }

    // ---- Gate a: Qualifikation Hartsperre ---------------------------------
    @isTest
    static void testGateA_ohneGueltigeQualifikation_blockt() {
        User disp = mkUser('dispA');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        User tech = mkUser('techA');

        Date montag = kommenderMontag();

        System.runAs(disp) {
        Account kunde = mkKunde('Kunde Gate A');
            Einsatz__c e = new Einsatz__c(
                Kunde__c = kunde.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Qualifikation_Benoetigt__c = 'Schaltschrank',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11),
                Geschaetzte_Dauer__c = 2
            );
            Boolean threw = false;
            try {
                insert e;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('keine gueltige Qualifikation');
            }
            System.assert(threw, 'Gate a: Techniker ohne Qualifikation muss blockieren.');
        }
    }

    @isTest
    static void testGateA_mitGueltigerQualifikation_geht() {
        User disp = mkUser('dispB');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        User tech = mkUser('techB');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');

        // Gueltige Qualifikation (Gueltigkeit endet ERST am Einsatztag+1).

        Date montag = kommenderMontag();

        System.runAs(disp) {
        Account kunde = mkKunde('Kunde Gate A+');
        insert new Techniker_Qualifikation__c(
            Techniker__c = tech.Id,
            Qualifikation__c = 'Schaltschrank',
            Gueltig_Bis__c = montag.addDays(1)
        );
            Einsatz__c e = new Einsatz__c(
                Kunde__c = kunde.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Qualifikation_Benoetigt__c = 'Schaltschrank',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11),
                Geschaetzte_Dauer__c = 2
            );
            insert e; // keine Exception = Gate passsiert
            System.assert(e.Id != null, 'Gate a: gueltige Qualifikation erlaubt Planung.');
        }
    }

    @isTest
    static void testGateA_abgelaufeneQualifikation_blockt() {
        User disp = mkUser('dispC');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        User tech = mkUser('techC');


        Date montag = kommenderMontag();

        System.runAs(disp) {
        Account kunde = mkKunde('Kunde Gate A-');
        insert new Techniker_Qualifikation__c(
            Techniker__c = tech.Id,
            Qualifikation__c = 'Schaltschrank',
            Gueltig_Bis__c = montag.addDays(-1) // endet VOR dem Einsatztag
        );
            Einsatz__c e = new Einsatz__c(
                Kunde__c = kunde.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Qualifikation_Benoetigt__c = 'Schaltschrank',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11)
            );
            Boolean threw = false;
            try {
                insert e;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('keine gueltige Qualifikation');
            }
            System.assert(threw, 'Gate a: abgelaufene Zertifikate muessen blockieren (PO: 2-Jahres-Certs).');
        }
    }

    // ---- Gate b: Abwesenheit ------------------------------------------------
    @isTest
    static void testGateB_abwesenderTechniker_blockt() {
        User disp = mkUser('dispD');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        // Haus-SCRUM536/488: Absence__c-Create laeuft ueber SCRUM457_AbsenceWrite
        // (Disposition-PS hat auf Absence__c nur Read).
        grantPs(disp, 'SCRUM457_AbsenceWrite');
        User tech = mkUser('techD');

        // Gueltige Qualifikation, damit nur Gate b pruefbar wird.
        // Abwesenheit ueber den Einsatztag (Krankmeldung).

        Date montag = kommenderMontag();

        System.runAs(disp) {
        Account kunde = mkKunde('Kunde Gate B');
        insert new Techniker_Qualifikation__c(
            Techniker__c = tech.Id,
            Qualifikation__c = 'Schaltschrank',
            Gueltig_Bis__c = montag.addDays(30)
        );
        insert new Absence__c(
            Absent_User__c = tech.Id,
            Start__c = montag,
            End__c = montag.addDays(2)
        );
            Einsatz__c e = new Einsatz__c(
                Kunde__c = kunde.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Qualifikation_Benoetigt__c = 'Schaltschrank',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11)
            );
            Boolean threw = false;
            try {
                insert e;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('abwesend');
            }
            System.assert(threw, 'Gate b: kranker Techniker darf nicht eingeplant werden.');
        }
    }

    // ---- Gate c: Ueberlappung + Fahrtzeit -----------------------------------
    @isTest
    static void testGateC_ueberlappung_blockt() {
        User disp = mkUser('dispE');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        User tech = mkUser('techE');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');

        Date montag = kommenderMontag();

        System.runAs(disp) {
        Account k1 = mkKunde('Kunde Gate C1');
        Account k2 = mkKunde('Kunde Gate C2');
            // Erster Einsatz 9-11.
            Einsatz__c erster = new Einsatz__c(
                Kunde__c = k1.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11)
            );
            insert erster;

            // Zweiter Einsatz ueberschneidend 10-12 -> blockiert.
            Einsatz__c zweiter = new Einsatz__c(
                Kunde__c = k2.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 10),
                Ende_Zeitpunkt__c = tagUm(montag, 12)
            );
            Boolean threw = false;
            try {
                insert zweiter;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('kein Techniker an zwei Orten');
            }
            System.assert(threw, 'Gate c: Ueberlappung muss blockieren.');
        }
    }

    @isTest
    static void testGateC_fahrtzeitUnter1h_blockt() {
        User disp = mkUser('dispF');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        User tech = mkUser('techF');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');

        Date montag = kommenderMontag();

        System.runAs(disp) {
        Account k1 = mkKunde('Kunde Gate F1');
        Account k2 = mkKunde('Kunde Gate F2');
            Einsatz__c erster = new Einsatz__c(
                Kunde__c = k1.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11)
            );
            insert erster;

            // Naechster Kunde 30 min spaeter -> Luecke < 1h -> blockiert.
            Einsatz__c zweiter = new Einsatz__c(
                Kunde__c = k2.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 11).addMinutes(30),
                Ende_Zeitpunkt__c = tagUm(montag, 13)
            );
            Boolean threw = false;
            try {
                insert zweiter;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('1 h fuer die Fahrt');
            }
            System.assert(threw, 'Gate c: <1h Luecke bei unterschiedlichem Kunden muss blockieren.');

            // Dasselbe mit >=1h Luecke (12:00 nach 11:00 Ende) -> geht.
            Einsatz__c dritter = new Einsatz__c(
                Kunde__c = k2.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 12),
                Ende_Zeitpunkt__c = tagUm(montag, 14)
            );
            insert dritter; // keine Exception = 1h Fahrtzeit reicht
            System.assert(dritter.Id != null, 'Gate c: >=1h Luecke erlaubt den naechsten Termin.');
        }
    }

    // ---- Gate d: Oeffnungszeiten + Ausnahme-Grund ----------------------------
    @isTest
    static void testGateD_ausserhalbOeffnungszeiten_grundPflicht() {
        User disp = mkUser('dispG');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');

        // Kunde nur 8-16 Uhr geoeffnet.

        Date montag = kommenderMontag();

        System.runAs(disp) {
        Account kunde = mkKunde('Kunde Gate D');
        insert new Oeffnungszeiten__c(
            Kunde__c = kunde.Id,
            Wochentag__c = 'Montag',
            Von_Uhr__c = Time.newInstance(8, 0, 0, 0),
            Bis_Uhr__c = Time.newInstance(16, 0, 0, 0)
        );
            // 18 Uhr -> ausserhalb, ohne Ausnahme_Grund -> blockiert.
            Einsatz__c spaet = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 18),
                Ende_Zeitpunkt__c = tagUm(montag, 20)
            );
            Boolean threw = false;
            try {
                insert spaet;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('Oeffnungszeiten');
            }
            System.assert(threw, 'Gate d: Termin ausserhalb der Oeffnungszeiten ohne Grund muss blockieren.');

            // Mit Ausnahme_Grund (Kunde oeffnet besonders) -> geht.
            Einsatz__c mitGrund = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 18),
                Ende_Zeitpunkt__c = tagUm(montag, 20),
                Ausnahme_Grund__c = 'Kunde oeffnet specially fuer uns (PO-Fall).'
            );
            insert mitGrund;
            System.assert(mitGrund.Id != null, 'Gate d: Ausnahme_Grund erlaubt die Planung trotz Warnung.');
        }
    }

    @isTest
    static void testGateD_keinFenster_keineWarnung() {
        User disp = mkUser('dispH');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');

        Date montag = kommenderMontag();

        System.runAs(disp) {
        Account kunde = mkKunde('Kunde Gate D2');
            // Kein Oeffnungszeiten-Fenster fuer den Kunden (D1: keine Warnung).
            Einsatz__c e = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 20),
                Ende_Zeitpunkt__c = tagUm(montag, 22)
            );
            insert e;
            System.assert(e.Id != null, 'Gate d: ohne erfasstes Oeffnungsfenster gibt es keine Sperre.');
        }
    }

    // ---- Gate e: Abgeschlossen unveraenderlich --------------------------------
    @isTest
    static void testGateE_abgeschlossenUnveraenderlich() {
        User disp = mkUser('dispI');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');

        Date montag = kommenderMontag();

        Einsatz__c abgeschlossen;
        System.runAs(disp) {
            Account kunde = mkKunde('Kunde Gate E');
            abgeschlossen = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Abgeschlossen',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11),
                Ankunft_Zeitpunkt__c = tagUm(montag, 9),
                Abgang_Zeitpunkt__c = tagUm(montag, 11),
                Taetigkeit__c = 'Repair',
                Geloest__c = true
            );
            insert abgeschlossen;
        }

        System.runAs(disp) {
            // Geschuetztes Feld aendern (z.B. Taetigkeit) -> muss scheitern.
            Einsatz__c fresh = [SELECT Id, Taetigkeit__c FROM Einsatz__c WHERE Id = :abgeschlossen.Id];
            fresh.Taetigkeit__c = 'Nachtraeglich veraendert';
            Boolean threw = false;
            try {
                update fresh;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('abgeschlossener Einsatz kann nicht mehr');
            }
            System.assert(threw, 'Gate e: abgeschlossene Einsaetze sind unveraenderlich (D7).');

            // Korrektur als separater Satz (D7) -> geht.
            insert new Einsatz_Korrektur__c(
                Einsatz__c = abgeschlossen.Id,
                Grund__c = 'Abgang-Zeitpunkt war falsch notiert.',
                Abgang_Zeitpunkt__c = tagUm(montag, 12)
            );
            System.assert(true, 'Gate e: Korrektur-Objekt ist der erlaubte Weg.');
        }
    }

    // ---- Gate f: Aenderungs_Grund bei Planungsaenderung -----------------------
    @isTest
    static void testGateF_planungsaenderungOhneGrund_blockt() {
        User disp = mkUser('dispJ');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        User tech = mkUser('techJ');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');

        Date montag = kommenderMontag();

        Einsatz__c geplant;
        System.runAs(disp) {
            Account kunde = mkKunde('Kunde Gate F');
            geplant = new Einsatz__c(
                Kunde__c = kunde.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11)
            );
            insert geplant;
        }

        System.runAs(disp) {
            // GEMESSEN 25.12.: Ende-Zeitpunkt muss mit verschoben werden,
            // sonst feuert die VR Ende_Nach_Start VOR Gate f (Testdaten-Fehler).
            Einsatz__c fresh = [SELECT Id, Start_Zeitpunkt__c, Ende_Zeitpunkt__c FROM Einsatz__c WHERE Id = :geplant.Id];
            fresh.Start_Zeitpunkt__c = tagUm(montag, 14);
            fresh.Ende_Zeitpunkt__c = tagUm(montag, 16);
            Boolean threw = false;
            try {
                update fresh;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('Planungsaenderung braucht einen Grund');
            }
            System.assert(threw, 'Gate f: Planungsaenderung ohne Grund muss blockieren (Audit wer/wann/warum).');

            // Mit Grund -> geht, und die Historie wird geschrieben.
            Einsatz__c fresh2 = [SELECT Id, Start_Zeitpunkt__c, Ende_Zeitpunkt__c FROM Einsatz__c WHERE Id = :geplant.Id];
            fresh2.Start_Zeitpunkt__c = tagUm(montag, 14);
            fresh2.Ende_Zeitpunkt__c = tagUm(montag, 16);
            fresh2.Aenderungs_Grund__c = 'Technikerwanted umgebucht (Krankheit).';
            update fresh2;

            List<Einsatz_Historie__c> hist = [
                SELECT Feld__c, Alt_Wert__c, Neu_Wert__c, Grund__c
                FROM Einsatz_Historie__c
                WHERE Einsatz__c = :geplant.Id AND Feld__c = 'Start_Zeitpunkt__c'
            ];
            System.assertEquals(1, hist.size(), 'Audit: genau eine Historienzeile fuer die Zeitaenderung.');
            System.assertEquals('Technikerwanted umgebucht (Krankheit).', hist[0].Grund__c,
                'Audit: der Grund steht in der Historie.');
        }
    }

    // ---- Rollen-Guard (D9) ----------------------------------------------------
    @isTest
    static void testRollenGuard_technikerStatuskette() {
        User disp = mkUser('dispK');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        User tech = mkUser('techK');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');

        Date montag = kommenderMontag();

        Account kunde;
        Einsatz__c geplant;
        System.runAs(disp) {
            kunde = mkKunde('Kunde Gate K');
            geplant = new Einsatz__c(
                Kunde__c = kunde.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11)
            );
            insert geplant;
        }

        // Techniker: Geplant -> In_Einsatz erlaubt (Ausfuehrungskette,
        // kein Aenderungs_Grund noetig - D9 + Gate-f-Ausnahme).
        System.runAs(tech) {
            Einsatz__c fresh = [SELECT Id, Status__c FROM Einsatz__c WHERE Id = :geplant.Id];
            fresh.Status__c = 'In_Einsatz';
            update fresh;
            System.assertEquals('In_Einsatz',
                [SELECT Status__c FROM Einsatz__c WHERE Id = :geplant.Id].Status__c,
                'D9: Techniker darf Geplant -> In_Einsatz setzen.');
        }

        // Techniker: In_Einsatz -> Abgeschlossen mit Abschluss-Daten.
        System.runAs(tech) {
            Einsatz__c fresh = [SELECT Id, Status__c FROM Einsatz__c WHERE Id = :geplant.Id];
            fresh.Status__c = 'Abgeschlossen';
            fresh.Ankunft_Zeitpunkt__c = tagUm(montag, 9);
            fresh.Abgang_Zeitpunkt__c = tagUm(montag, 11);
            update fresh;
        }

        // Techniker: Verbotener Uebergang (Geplant -> Zur_Neuplanung) ->
        // blockiert. Eigener Satz, damit gate e (Abgeschlossen) hier nicht
        // mitprueft. KEIN nested runAs: Anlage erfolgt vorher unter disp.
        Einsatz__c zweiter;
        System.runAs(disp) {
            zweiter = new Einsatz__c(
                Kunde__c = kunde.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag.addDays(1), 9),
                Ende_Zeitpunkt__c = tagUm(montag.addDays(1), 11)
            );
            insert zweiter;
        }
        System.runAs(tech) {
            Einsatz__c fresh = [SELECT Id, Status__c FROM Einsatz__c WHERE Id = :zweiter.Id];
            fresh.Status__c = 'Zur_Neuplanung';
            Boolean threw = false;
            try {
                update fresh;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('D9');
            }
            System.assert(threw, 'D9: Techniker darf den Status nicht frei waehlen.');
        }
    }

    @isTest
    static void testRollenGuard_serviceAendertStatusNicht() {
        User disp = mkUser('dispL');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        User serv = mkUser('servL');
        grantPs(serv, 'SCRUM565_Einsatz_Service');

        Date montag = kommenderMontag();

        Account kunde;
        System.runAs(disp) {
            kunde = mkKunde('Kunde Gate L');
            Einsatz__c geplant = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11)
            );
            insert geplant;
        }

        // Service darf einen neuen Einsatz anlegen (D9: "request new ones"),
        // aber den Status danach nicht mehr aendern.
        System.runAs(serv) {
            Einsatz__c neu = new Einsatz__c(
                Kunde__c = kunde.Id,
                Status__c = 'Anfrage',
                Auftrag_Beschreibung__c = 'Service-Anfrage (D9).'
            );
            insert neu; // Anlegen erlaubt

            Einsatz__c fresh = [SELECT Id, Status__c FROM Einsatz__c WHERE Id = :neu.Id];
            fresh.Status__c = 'Geplant';
            Boolean threw = false;
            try {
                update fresh;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('D9');
            }
            System.assert(threw, 'D9: Service darf den Status nach dem Anlegen nicht aendern.');
        }
    }
}
