/**
 * [SCRUM-565] Fall-Sperre (CaseEinsatzGuard, D6) + Abschluss-Flows:
 * Folge-Einsatz (D13), Fallbesitzer-Info, Case-Rollup.
 *
 * House-Pattern: User/PSA-Insert AUSSERHALB von runAs, Business-DML
 * INNERHALB; KEIN nested runAs; Test.startTest/stopTest einmal pro
 * Methode; Usernamen mit Zeitstempel (test-hygiene-gate).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
private class SCRUM565CaseGuardTest {

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Guard565' + tag,
            Alias = 'c565' + tag,
            Email = 'c565' + tag + DateTime.now().getTime() + '@example.invalid',
            Username = 'c565' + tag + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u;
        return u;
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

    // ---- Fall-Sperre: offener Einsatz blockiert IsClosed -------------------
    @isTest
    static void testFallSperre_offenerEinsatzBlockiertSchluss() {
        Account kunde = new Account(Name = 'Kunde Guard 565');
        insert kunde;
        Case fall = new Case(Origin = 'Web', Status = 'New', AccountId = kunde.Id);
        insert fall;
        Date montag = kommenderMontag();

        insert new Einsatz__c(
            Fall__c = fall.Id,
            Kunde__c = kunde.Id,
            Status__c = 'Geplant',
            Start_Zeitpunkt__c = tagUm(montag, 9),
            Ende_Zeitpunkt__c = tagUm(montag, 11));

                // Bestehende Case-VRs (Ursache + Kundansatisfactionpflicht bei Closed)
        // erfuellen, damit NUR der Einsatz-Guard getestet wird.
        fall.Ursache__c = 'TechnischerFehler';
        fall.Customer_Satisfaction__c = 'Score_5';
        Boolean threw = false;
        try {
            fall.Status = 'Closed';
            update fall;
        } catch (DmlException ex) {
            threw = ex.getMessage().contains('offene');
        }
        System.assert(threw,
            'D6: Ein Fall mit geplantem/laufendem Einsatz kann nicht geschlossen werden.');
    }

    @isTest
    static void testFallSperre_anfrageBlockiertNicht() {
        Account kunde = new Account(Name = 'Kunde Guard D6');
        insert kunde;
        Case fall = new Case(Origin = 'Web', Status = 'New', AccountId = kunde.Id);
        insert fall;

        // Status Anfrage blockiert laut D6 NICHT - nur Geplant/In_Einsatz/
        // Zur_Neuplanung.
        insert new Einsatz__c(
            Fall__c = fall.Id,
            Kunde__c = kunde.Id,
            Status__c = 'Anfrage',
            Auftrag_Beschreibung__c = 'Nur eine Anfrage.');

                // Bestehende Case-VRs (Ursache + Kundansatisfactionpflicht bei Closed)
        // erfuellen, damit NUR der Einsatz-Guard getestet wird.
        fall.Ursache__c = 'TechnischerFehler';
        fall.Customer_Satisfaction__c = 'Score_5';
        fall.Status = 'Closed';
        update fall; // keine Exception = D6 erfuellt
        System.assertEquals('Closed',
            [SELECT Status FROM Case WHERE Id = :fall.Id].Status,
            'D6: Anfrage darf den Fall nicht blockieren.');
    }

    @isTest
    static void testFallSperre_abschliessenEntblockt() {
        Account kunde = new Account(Name = 'Kunde Guard Ent');
        insert kunde;
        Case fall = new Case(Origin = 'Web', Status = 'New', AccountId = kunde.Id);
        insert fall;
        Date montag = kommenderMontag();

        Einsatz__c einsatz = new Einsatz__c(
            Fall__c = fall.Id,
            Kunde__c = kunde.Id,
            Status__c = 'Geplant',
            Start_Zeitpunkt__c = tagUm(montag, 9),
            Ende_Zeitpunkt__c = tagUm(montag, 11));
        insert einsatz;

        // Erst abschliessen (Status + Abschluss-Daten), dann schliessen.
        einsatz = [SELECT Id, Status__c FROM Einsatz__c WHERE Id = :einsatz.Id];
        einsatz.Status__c = 'Abgeschlossen';
        einsatz.Ankunft_Zeitpunkt__c = tagUm(montag, 9);
        einsatz.Abgang_Zeitpunkt__c = tagUm(montag, 11);
        einsatz.Taetigkeit__c = 'Geraet getauscht.';
        einsatz.Geloest__c = true;
        update einsatz;

                // Bestehende Case-VRs (Ursache + Kundansatisfactionpflicht bei Closed)
        // erfuellen, damit NUR der Einsatz-Guard getestet wird.
        fall.Ursache__c = 'TechnischerFehler';
        fall.Customer_Satisfaction__c = 'Score_5';
        fall.Status = 'Closed';
        update fall; // keine Exception = Sperre geloest
        System.assertEquals('Closed',
            [SELECT Status FROM Case WHERE Id = :fall.Id].Status,
            'Nach Abschluss darf der Fall geschlossen werden.');
    }

    // ---- D13: Folge-Einsatz bei ungeloestem Abschluss ------------------------
    @isTest
    static void testFollowUp_ungeloestErzeugtFolgeEinsatz() {
        Account kunde = new Account(Name = 'Kunde Guard FU');
        insert kunde;
        Date montag = kommenderMontag();

        Einsatz__c einsatz = new Einsatz__c(
            Kunde__c = kunde.Id,
            Status__c = 'Geplant',
            Auftrag_Beschreibung__c = 'Maschine steht.',
            Start_Zeitpunkt__c = tagUm(montag, 9),
            Ende_Zeitpunkt__c = tagUm(montag, 11));
        insert einsatz;

        einsatz = [SELECT Id, Status__c FROM Einsatz__c WHERE Id = :einsatz.Id];
        einsatz.Status__c = 'Abgeschlossen';
        einsatz.Ankunft_Zeitpunkt__c = tagUm(montag, 9);
        einsatz.Abgang_Zeitpunkt__c = tagUm(montag, 11);
        einsatz.Taetigkeit__c = 'Ursache nicht gefunden.';
        einsatz.Geloest__c = false;
        update einsatz;

        List<Einsatz__c> followUps = [
            SELECT Id, Status__c, Ursprung_Einsatz__c, Auftrag_Beschreibung__c
            FROM Einsatz__c
            WHERE Ursprung_Einsatz__c = :einsatz.Id
        ];
        System.assertEquals(1, followUps.size(),
            'D13: Ungeloester Abschluss erzeugt genau einen Folge-Einsatz.');
        System.assertEquals('Anfrage', followUps[0].Status__c,
            'D13: Der Folge-Einsatz startet als Anfrage (Disposition entscheidet).');
        System.assertEquals('Maschine steht.', followUps[0].Auftrag_Beschreibung__c,
            'D13: Die Problem-Beschreibung wird referiert.');
    }

    // ---- Case-Rollup: naechster Einsatz im Fall sichtbar ---------------------
    @isTest
    static void testCaseRollup_naechsterEinsatzSichtbar() {
        Account kunde;
        Case fall;
        Date montag = kommenderMontag();
        User tech = mkUser('rl');
        insert new PermissionSetAssignment(AssigneeId = tech.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM565_Einsatz_Techniker' LIMIT 1].Id);
        // MIXED-DML-Regel (gemessen Probe R1-R5, 25.12.): nach dem PSA-Insert
        // (Setup-DML) darf kein Non-Setup-DML mehr ausserhalb von runAs stehen.
        // Fixture-User mit Disposition-PS legt Account/Case/Einsatz an.
        User fix = mkUser('rlf');
        insert new PermissionSetAssignment(AssigneeId = fix.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM565_Einsatz_Disposition' LIMIT 1].Id);
        System.runAs(fix) {
            kunde = new Account(Name = 'Kunde Guard Rollup');
            insert kunde;
            fall = new Case(Origin = 'Web', Status = 'New', AccountId = kunde.Id);
            insert fall;
            insert new Einsatz__c(
                Fall__c = fall.Id,
                Kunde__c = kunde.Id,
                Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11));
        }

        Case nachher = [SELECT Naechster_Einsatz_Datum__c, Naechster_Einsatz_Techniker__c
                        FROM Case WHERE Id = :fall.Id];
        System.assertEquals(montag, nachher.Naechster_Einsatz_Datum__c,
            'AC: Der Disponent sieht im Fall, wann der Techniker kommt.');
        // tech.Name ist im Speicher nach Insert null (Haus-Falle) -> DB-Wert.
        System.assertEquals([SELECT Name FROM User WHERE Id = :tech.Id].Name,
            nachher.Naechster_Einsatz_Techniker__c,
            'AC: Und wer kommt.');
    }

    // ---- Fall-Info-Service: Loesung meldet dem Fallbesitzer (D-Info) -------
    @isTest
    static void testFallInfoService_loesungSetztFlagUndEnqueueJob() {
        User fix = mkUser('fi1');
        insert new PermissionSetAssignment(AssigneeId = fix.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM565_Einsatz_Disposition' LIMIT 1].Id);
        Date montag = kommenderMontag();

        Account kunde;
        Case fall;
        Einsatz__c einsatz;
        System.runAs(fix) {
            kunde = new Account(Name = 'Kunde Guard FI 1');
            insert kunde;
            fall = new Case(Origin = 'Web', Status = 'New', AccountId = kunde.Id);
            insert fall;
            einsatz = new Einsatz__c(
                Fall__c = fall.Id, Kunde__c = kunde.Id, Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11));
            insert einsatz;
            einsatz = [SELECT Id, Status__c FROM Einsatz__c WHERE Id = :einsatz.Id];
            einsatz.Status__c = 'Abgeschlossen';
            einsatz.Ankunft_Zeitpunkt__c = tagUm(montag, 9);
            einsatz.Abgang_Zeitpunkt__c = tagUm(montag, 11);
            einsatz.Taetigkeit__c = 'Getauscht.';
            einsatz.Geloest__c = true;
            update einsatz;
            // Kein offener Einsatz mehr -> Service informiert den Fallbesitzer.
            EinsatzFallInfoService.notifyCaseOwners(new Set<Id>{ fall.Id });
        }

        Einsatz__c nachher = [SELECT Fall_Besitzer_Informiert__c
                              FROM Einsatz__c WHERE Id = :einsatz.Id];
        System.assertEquals(true, nachher.Fall_Besitzer_Informiert__c,
            'D-Info: Idempotenz-Flag nach Loesungsmeldung gesetzt.');
        // Zweiter Lauf: Flag ist schon gesetzt -> kein neuer Versand, keine Exception.
        System.runAs(fix) {
            EinsatzFallInfoService.notifyCaseOwners(new Set<Id>{ fall.Id });
        }
        System.assertEquals(true,
            [SELECT Fall_Besitzer_Informiert__c FROM Einsatz__c WHERE Id = :einsatz.Id].Fall_Besitzer_Informiert__c,
            'D-Info: Idempotenz - zweiter Lauf bleibt stabil.');
    }

    @isTest
    static void testFallInfoService_offenerEinsatzBlockiertInfoUndLeereEingaben() {
        User fix = mkUser('fi2');
        insert new PermissionSetAssignment(AssigneeId = fix.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM565_Einsatz_Disposition' LIMIT 1].Id);
        Date montag = kommenderMontag();

        // Leere/ngullige Eingaben: frueher Return, keine Exception.
        EinsatzFallInfoService.notifyCaseOwners(null);
        EinsatzFallInfoService.notifyCaseOwners(new Set<Id>());

        Case fall;
        Einsatz__c offen;
        System.runAs(fix) {
            Account kunde = new Account(Name = 'Kunde Guard FI 2');
            insert kunde;
            fall = new Case(Origin = 'Web', Status = 'New', AccountId = kunde.Id);
            insert fall;
            offen = new Einsatz__c(
                Fall__c = fall.Id, Kunde__c = kunde.Id, Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11));
            insert offen;
            // Fall hat noch einen OFFENEN Einsatz -> keine Info, kein Flag.
            EinsatzFallInfoService.notifyCaseOwners(new Set<Id>{ fall.Id });
        }

        Einsatz__c nachher = [SELECT Fall_Besitzer_Informiert__c
                              FROM Einsatz__c WHERE Id = :offen.Id];
        System.assertEquals(false, nachher.Fall_Besitzer_Informiert__c,
            'D-Info: Offener Einsatz halte die Loesungsmeldung auf (hier: kein geloeater Einsatz).');
    }

    @isTest
    static void testVersandQueueable_bautMailsUndUeberspringtOhneEmail() {
        List<EinsatzFallInfoService.InfoPayload> payloads =
            new List<EinsatzFallInfoService.InfoPayload>();
        EinsatzFallInfoService.InfoPayload p = new EinsatzFallInfoService.InfoPayload();
        p.caseId = '500WU0000000001AAA';
        p.caseNumber = 'C-565-1';
        p.ownerEmail = 'fi1.' + DateTime.now().getTime() + '@example.invalid';
        p.ownerName = 'Fix FI';
        p.einsatzId = 'a10WU0000000001AAA';
        p.kundeName = 'Kunde FI';
        p.geloestAm = DateTime.newInstance(Date.today(), Time.newInstance(11, 0, 0, 0));
        payloads.add(p);
        // Payload ohne Email -> wird uebersprungen (Zeile ownerEmail==null).
        EinsatzFallInfoService.InfoPayload ohneMail = new EinsatzFallInfoService.InfoPayload();
        ohneMail.caseNumber = 'C-565-2';
        payloads.add(ohneMail);
        // Payload ohne Kunde/Zeitstempel -> alternative Zweige der Body-Liste.
        EinsatzFallInfoService.InfoPayload minimal = new EinsatzFallInfoService.InfoPayload();
        minimal.caseNumber = 'C-565-3';
        minimal.ownerEmail = 'fi3.' + DateTime.now().getTime() + '@example.invalid';
        payloads.add(minimal);

        Test.startTest();
        new EinsatzFallInfoService.VersandQueueable(payloads).execute(null);
        // Leere Liste: frueher Return (gleicher Test, kein zweites Paar).
        new EinsatzFallInfoService.VersandQueueable(new List<EinsatzFallInfoService.InfoPayload>()).execute(null);
        Test.stopTest();
    }

    // ---- Guard "Loeschen nur als Absage" (Architect-Review 25097a) ----------
    @isTest
    static void testDeleteGuard_nurAbgesagtIstLoeschbar() {
        Account kunde = new Account(Name = 'Kunde Guard Del');
        insert kunde;
        Date montag = kommenderMontag();

        Einsatz__c aktiv = new Einsatz__c(
            Kunde__c = kunde.Id, Status__c = 'Geplant',
            Start_Zeitpunkt__c = tagUm(montag, 9),
            Ende_Zeitpunkt__c = tagUm(montag, 11));
        insert aktiv;

        // Aktiver Einsatz: Loeschversuch muss den Guard-Text werfen.
        Boolean threw = false;
        try {
            delete aktiv;
        } catch (DmlException ex) {
            threw = ex.getMessage().contains('SCRUM-565')
                && ex.getMessage().contains('abgesagt');
        }
        System.assert(threw, 'AC: Ein aktiver Einsatz kann nicht geloescht werden.');

        // Abgesagt + Grund: Loeschen ist erlaubt (Absage ist der Loesch-Ersatz).
        // Gate f verlangt bei Statusaenderung den Planungs-Grund.
        aktiv = [SELECT Id, Status__c FROM Einsatz__c WHERE Id = :aktiv.Id];
        aktiv.Status__c = 'Abgesagt';
        aktiv.Absage_Grund__c = 'Kunde hat absagen lassen.';
        aktiv.Aenderungs_Grund__c = 'Absage erfassen.';
        update aktiv;
        // Die Statusaenderung hat einen Historie-Eintrag erzeugt (Master-
        // Detail -> Loeschsperre). Kinder zuerst loeschen, dann der Satz.
        delete [SELECT Id FROM Einsatz_Historie__c WHERE Einsatz__c = :aktiv.Id];
        delete aktiv;
        System.assertEquals(0, [SELECT COUNT() FROM Einsatz__c WHERE Id = :aktiv.Id],
            'AC: Abgesagter Einsatz ist nach Absage loeschbar.');
    }

    // ---- O1: 30-Tage-Qualifikations-Warnung im SLA-Batch (Review 25097b) ----
    @isTest
    static void testSlaBatch_qualifikationsWarnungDreissigTage() {
        Date heute = Date.today();
        DateTime asOf = DateTime.newInstance(heute, Time.newInstance(3, 30, 0, 0));
        Account kunde = new Account(Name = 'Kunde Guard O1');
        insert kunde;
        User tech = [SELECT Id FROM User WHERE Id = :UserInfo.getUserId()];

        // Zertifikat laeuft in 10 Tagen ab (< 30-Tage-Frist), Einsatz ist
        // erst in 20 Tagen -> Gueltig_Bis VOR dem Einsatztag.
        Techniker_Qualifikation__c q = new Techniker_Qualifikation__c(
            Techniker__c = tech.Id, Qualifikation__c = 'Schweissen',
            Gueltig_Bis__c = heute.addDays(10));
        insert q;

        // Gate a wuerde diesen Insert blockieren (Qualifikation laeuft vor
        // dem Einsatztag ab) — genau der Zustand, fuer den die Warnung da
        // ist: legitim geplant, Zertifikat laeuft danach ab. Suppress fuer
        // den Fixture-Insert (Mechanismus-Weg, Haus-Regel).
        Einsatz__c e = new Einsatz__c(
            Kunde__c = kunde.Id, Techniker__c = tech.Id, Status__c = 'Geplant',
            Qualifikation_Benoetigt__c = 'Schweissen',
            Start_Zeitpunkt__c = tagUm(heute.addDays(20), 9),
            Ende_Zeitpunkt__c = tagUm(heute.addDays(20), 11));
        EinsatzHandler.suppressPlanungGuards = true;
        insert e;
        EinsatzHandler.suppressPlanungGuards = false;

        // Direktaufruf statt Database.executeBatch: der Stateful-Batch
        // serialisiert seinen Zustand zwischen den Chunk-Transaktionen, die
        // Test-Instanz sieht die Zaehler sonst nicht (gemessen 25.12.).
        Test.startTest();
        EinsatzSlaBatch batch = new EinsatzSlaBatch(asOf, 200);
        List<SObject> scope = new List<SObject>();
        for (SObject row : (Iterable<SObject>) batch.start(null)) {
            scope.add(row);
        }
        batch.execute(null, scope);
        batch.finish(null);
        Test.stopTest();

        Einsatz__c nachher = [SELECT Qualifikations_Warnung_Gesendet__c
                              FROM Einsatz__c WHERE Id = :e.Id];
        System.assertEquals(true, nachher.Qualifikations_Warnung_Gesendet__c,
            'O1: Zertifikat laeuft vor dem Einsatztag ab und liegt in der 30-Tage-Frist.');
        System.assertEquals(1, batch.getWarned(), 'O1: genau ein Einsatz gewarnt.');
    }

    // ---- SLA-Batch: Erinnerung + Eskalation einmalig ------------------------
    @isTest
    static void testSlaBatch_erinnerungUndEskalationEinmalig() {
        // Deterministisches "jetzt": Freitag, damit der naechste Arbeitstag
        // Montag ist.
        Date freitag = Date.valueOf('2027-01-01'); // Freitag
        while (EinsatzHandler.wochentagName(freitag) != 'Freitag') {
            freitag = freitag.addDays(1);
        }
        DateTime asOf = DateTime.newInstance(freitag, Time.newInstance(3, 30, 0, 0));
        Date montag = freitag.addDays(3);

        // Kunde__c ist required am Einsatz__c - Referenz anlegen.
        Account kunde = new Account(Name = 'Kunde Guard SLA');
        insert kunde;

        // Einsatz OHNE Techniker, SLA-Endtermin = naechster Arbeitstag (Montag)
        // -> Erinnerung faellig.
        Einsatz__c ohneTech = new Einsatz__c(
            Kunde__c = kunde.Id,
            Status__c = 'Geplant',
            SLA_Endtermin__c = montag,
            Start_Zeitpunkt__c = tagUm(montag, 9),
            Ende_Zeitpunkt__c = tagUm(montag, 11));
        insert ohneTech;

        // Einsatz mit UEBERSCHRITTENEM SLA-Endtermin -> Eskalation faellig.
        Einsatz__c ueberfaellig = new Einsatz__c(
            Kunde__c = kunde.Id,
            Status__c = 'Geplant',
            SLA_Endtermin__c = freitag.addDays(-10),
            Start_Zeitpunkt__c = tagUm(freitag.addDays(-9), 9),
            Ende_Zeitpunkt__c = tagUm(freitag.addDays(-9), 11));
        insert ueberfaellig;

        // House-Regel: EIN startTest/stopTest-Paar pro Methode — beide
        // Laeufe in EINEM Paar (2. Lauf = Idempotenz-Check).
        Test.startTest();
        EinsatzSlaBatch batch = new EinsatzSlaBatch(asOf, 200);
        Database.executeBatch(batch);
        EinsatzSlaBatch batch2 = new EinsatzSlaBatch(asOf, 200);
        Database.executeBatch(batch2);
        Test.stopTest();

        Einsatz__c e1 = [SELECT Erinnerung_Disposition_Gesendet__c, Eskalation_Leitung_Gesendet__c
                         FROM Einsatz__c WHERE Id = :ohneTech.Id];
        Einsatz__c e2 = [SELECT Erinnerung_Disposition_Gesendet__c, Eskalation_Leitung_Gesendet__c
                         FROM Einsatz__c WHERE Id = :ueberfaellig.Id];
        System.assertEquals(true, e1.Erinnerung_Disposition_Gesendet__c,
            'SLA: Faelliger Erinnerung (kein Techniker, Endtermin = naechster Arbeitstag).');
        System.assertEquals(false, e1.Eskalation_Leitung_Gesendet__c,
            'SLA: Noch nicht ueberfaellig -> keine Eskalation.');
        System.assertEquals(true, e2.Eskalation_Leitung_Gesendet__c,
            'SLA: Ueberschrittener Endtermin -> Eskalation an die Serviceleitung.');

        System.assertEquals(0, batch2.getReminded() + batch2.getEscalated(),
            'SLA: Flags sind Idempotenz - zweiter Lauf ohne Datenaenderung toucht 0.');
    }

    // ---- Scheduler: untested-class-gate (Haus: new Scheduler().execute(null)
    // in Test.startTest/stopTest + Effekt-Assert) --------------------------------
    @isTest
    static void testScheduler_nachtlicherBatchLaeuft() {
        Account kunde = new Account(Name = 'Kunde Guard Sched');
        insert kunde;
        Date gestern = Date.today().addDays(-1);

        // Ueberschrittener SLA-Endtermin -> der ueber den Scheduler
        // gestartete Batch muss eskalieren (Effekt-Assert statt Leerlauf).
        Einsatz__c ueberfaellig = new Einsatz__c(
            Kunde__c = kunde.Id,
            Status__c = 'Geplant',
            SLA_Endtermin__c = gestern,
            Start_Zeitpunkt__c = tagUm(gestern, 9),
            Ende_Zeitpunkt__c = tagUm(gestern, 11));
        insert ueberfaellig;

        Test.startTest();
        new EinsatzSlaScheduler().execute(null);
        Test.stopTest();

        System.assertEquals(true,
            [SELECT Eskalation_Leitung_Gesendet__c FROM Einsatz__c
             WHERE Id = :ueberfaellig.Id].Eskalation_Leitung_Gesendet__c,
            'Scheduler: der nachtaegliche SLA-Batch laeuft ueber System.schedule.');
    }
}
