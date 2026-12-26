/**
 * [SCRUM-566] VerbrauchTest (AK5/AK6/AK8 + Design-Test-Strategie):
 * AK5 Van-Buchung (Minderung, Clamp nie unter null, Fehlbetrag -> Bestandsdifferenz,
 * Abschluss nicht blockiert), Van-Grenze (Techniker nur eigene Einsätze),
 * AK6 Wiederfehlschlag (6-Monats-Fenster, gleiches Geraet),
 * AK8 Zahlungspflichtig-Snapshot (Wartungsvertrag).
 *
 * Fixture-Regeln (Haus 442/504/565): Setup-DML (User+PSA) STRIKT VOR Business-DML;
 * Business-DML inside System.runAs; Negative-Probes als Flag+Message, Asserts
 * OUTSIDE try (Haus 430/470/515).
 */
@isTest
private class SCRUM566VerbrauchTest {

    /** Anlage Kette: Kunde + Einsatz(Techniker) + Teil + ZL + Van + FUellung. */
    private class Setup {
        Account kunde;
        Einsatz__c einsatz;
        Ersatzteil__c teil;
        Lagerbestand__c zl;
        Lagerbestand__c van;
    }

    private static Setup setupVerbrauch(User fix, Id technikerId, String tag,
                                        Decimal zlMenge, Decimal vanMenge, Boolean vertrag) {
        Setup s = new Setup();
        // Wartungsvertrag direkt beim ANLEGEN setzen (Insert), nicht per Update:
        // Apex-DML umgeht Feld-FLS (Haus 430/470), Objekt-Level-CUD fuer Account
        // ist gemessen vorhanden (SCRUM565CaseGuardTest-Pattern).
        s.kunde = new Account(Name = 'Kunde ' + tag, Wartungsvertrag__c = vertrag);
        insert s.kunde;
        s.einsatz = SCRUM566TestFixtures.einsatz(s.kunde.Id, technikerId, 'In_Einsatz',
            'Normal', DateTime.newInstance(Date.today(), Time.newInstance(8, 0, 0, 0)));
        s.teil = SCRUM566TestFixtures.teil(tag, 0);
        s.zl = SCRUM566TestFixtures.zlRow(s.teil.Id);
        if (zlMenge > 0) {
            SCRUM566TestFixtures.warenannahme(s.teil.Id, s.zl.Id, zlMenge, 'WA ' + zlMenge);
        }
        s.van = SCRUM566TestFixtures.vanRow(s.teil.Id, technikerId);
        if (vanMenge > 0) {
            SCRUM566TestFixtures.umlagerung(s.teil.Id, s.zl.Id, s.van.Id, vanMenge,
                'Van-Befuellung ' + vanMenge);
        }
        return s;
    }

    @isTest
    static void ak5_verbrauchMindertVanUndBuchtBewegung() {
        User fix = SCRUM566TestFixtures.fixtureUser('v1');
        Test.startTest();
        System.runAs(fix) {
            Setup s = setupVerbrauch(fix, fix.Id, 'V1', 10, 5, false);

            insert new Verbrauch__c(Einsatz__c = s.einsatz.Id, Ersatzteil__c = s.teil.Id,
                Menge__c = 3);

            System.assertEquals(2,
                [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :s.van.Id].Menge__c,
                'Van muss um 3 gemindert sein (5-3=2)');
            List<Lagerbewegung__c> bew = [SELECT Bewegungstyp__c, Menge__c, Grund__c
                                          FROM Lagerbewegung__c
                                          WHERE Ersatzteil__c = :s.teil.Id
                                            AND Bewegungstyp__c = 'Verbrauch'];
            System.assertEquals(1, bew.size(), 'Verbrauch muss als Bewegung auditierbar sein');
            System.assertEquals(3, bew[0].Menge__c, 'Bewegungsmenge = verbrauchte Menge');
            // Keine Differenz, weil alles aus dem Van kam
            System.assertEquals(0, [SELECT COUNT() FROM Bestandsdifferenz__c
                                    WHERE Ersatzteil__c = :s.teil.Id],
                'Kein Fehlbetrag -> keine Bestandsdifferenz');
        }
        Test.stopTest();
    }

    @isTest
    static void ak5_verbrauchUeberVanClampUndBestandsdifferenz() {
        User fix = SCRUM566TestFixtures.fixtureUser('v2');
        Test.startTest();
        System.runAs(fix) {
            // Van hat 2, verbraucht werden 5 -> Clamp: 2 gebucht, 3 als Differenz
            Setup s = setupVerbrauch(fix, fix.Id, 'V2', 10, 2, false);

            insert new Verbrauch__c(Einsatz__c = s.einsatz.Id, Ersatzteil__c = s.teil.Id,
                Menge__c = 5);

            System.assertEquals(0,
                [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :s.van.Id].Menge__c,
                'Van darf NIE unter null fallen (Clamp)');
            List<Bestandsdifferenz__c> diff = [SELECT Fehlbetrag__c, Status__c, Einsatz__c,
                                                Techniker__c
                                              FROM Bestandsdifferenz__c
                                              WHERE Ersatzteil__c = :s.teil.Id];
            System.assertEquals(1, diff.size(), 'Fehlbetrag muss als Bestandsdifferenz festgehalten werden');
            System.assertEquals(3, diff[0].Fehlbetrag__c, 'Differenz = 5 - 2 = 3');
            System.assertEquals('Offen', diff[0].Status__c, 'Differenz startet Offen (Klaerung Lager)');
            System.assertEquals(s.einsatz.Id, diff[0].Einsatz__c, 'Differenz referenziert den Einsatz');
            // Verbrauch-Datensatz bleibt mit voller Menge stehen (Fakt: Teil ist in der Maschine)
            System.assertEquals(5,
                [SELECT Menge__c FROM Verbrauch__c WHERE Einsatz__c = :s.einsatz.Id].Menge__c,
                'Die verbrauchte Menge am Verbrauch bleibt vollstaendig (nichts geht verloren)');
            System.assertEquals(3,
                [SELECT Van_Fehlbetrag__c FROM Verbrauch__c
                  WHERE Einsatz__c = :s.einsatz.Id].Van_Fehlbetrag__c,
                'Fehlbetrag wird am Verbrauch vermerkt');
        }
        Test.stopTest();
    }

    @isTest
    static void ak5_verbrauchOhneVanZeileAllesDifferenz() {
        // Haus-MIXED-DML: ALLE User+PSA (Setup-DML) im Systemkontext VOR der Business-DML.
        User fix = SCRUM566TestFixtures.fixtureUser('v3');
        User anderer = SCRUM566TestFixtures.mkUser('v3ander', new List<String>{'SCRUM566_Techniker'});
        Test.startTest();
        System.runAs(fix) {
            // Einsatz mit Techniker OHNE Van-Zeile fuer das Teil ->
            // gebucht=0, alles Fehlbetrag; der Insert darf KEINEN werfen
            // (AK5: Abschluss wird nie blockiert, "nothing may get lost silently").
            Setup s = setupVerbrauch(fix, anderer.Id, 'V3', 10, 0, false);

            insert new Verbrauch__c(Einsatz__c = s.einsatz.Id, Ersatzteil__c = s.teil.Id,
                Menge__c = 4);

            System.assertEquals(4,
                [SELECT Fehlbetrag__c FROM Bestandsdifferenz__c
                  WHERE Ersatzteil__c = :s.teil.Id].Fehlbetrag__c,
                'Ohne Van-Bestand ist der ganze Verbrauch eine Differenz');
            System.assertEquals(0,
                [SELECT COUNT() FROM Lagerbewegung__c
                  WHERE Bewegungstyp__c = 'Verbrauch'],
                'Ohne Van-Buchung entsteht keine Verbrauchs-Bewegung');
        }
        Test.stopTest();
    }

    @isTest
    static void ak3_vanGrenzeTechnikerNurEigeneEinsaetze() {
        // Haus-MIXED-DML: ALLE User+PSA (Setup-DML) im Systemkontext VOR der Business-DML.
        User fix = SCRUM566TestFixtures.fixtureUser('v4');
        User tech = SCRUM566TestFixtures.technikerUser('v4tech');
        User tech2 = SCRUM566TestFixtures.mkUser('v4tech2', new List<String>{'SCRUM566_Techniker'});
        Setup s;
        Setup s2;
        // Haus-Regel: Test.startTest/stopTest NUR EINMAL je Methode (2. Paar ->
        // FinalException). Fixture-DML + Negativ-Probe + Positiv-Buchung laufen
        // in EINEM Testkontext.
        Test.startTest();
        System.runAs(fix) {
            s = setupVerbrauch(fix, fix.Id, 'V4', 10, 5, false);
            s2 = setupVerbrauch(fix, tech2.Id, 'V4b', 10, 5, false);
        }
        // Negativa (eigener Top-Level-runAs-Block, KEIN nested runAs — Haus-Regel):
        // Techniker-Only-User darf NICHT fuer fremde Einsätze verbrauchen.
        Boolean failed = false;
        String msg = '';
        try {
            System.runAs(tech) {
                insert new Verbrauch__c(Einsatz__c = s.einsatz.Id,
                    Ersatzteil__c = s.teil.Id, Menge__c = 1);
            }
        } catch (Exception e) {
            failed = true;
            msg = e.getMessage();
        }
        System.assertEquals(true, failed,
            'Van-Grenze muss Verbrauch fuer fremde Einsätze ablehnen');
        System.assert(msg.contains('Van-Grenze'),
            'Fehlermeldung muss die Van-Grenze benennen, war: ' + msg);

        // Positiva: tech2 bucht fuer SEINEN eigenen Einsatz -> geht.
        System.runAs(tech2) {
            insert new Verbrauch__c(Einsatz__c = s2.einsatz.Id,
                Ersatzteil__c = s2.teil.Id, Menge__c = 2);
        }
        Test.stopTest();
        System.runAs(fix) {
            System.assertEquals(3,
                [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :s2.van.Id].Menge__c,
                'Eigener Van darf vom Techniker selbst gebucht werden (5-2=3)');
        }
    }

    @isTest
    static void ak6_wiederfehlschlagGleichesGeraetInnerhalbSechsMonate() {
        // Haus-MIXED-DML + KEIN nested runAs: alle User zuerst, dann
        // aufeinanderfolgende Top-Level-runAs-Blocke.
        // 564-Handler-Guard: Delivered_Device braucht Product__c. Product2-Insert
        // steht otherwise auf/ vor PSA-DML der Fixtures -> MIXED_DML (Run-3/4).
        // Haus-Muster SCRUM-550 adminUser(): runAs auf den EIGENEN Running User
        // ist ein eigener Savepoint und isoliert den Seed gegen die PSA-DML.
        Product2 p566;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            p566 = new Product2(Name = 'P-566-V5-' + System.now().getTime(),
                ProductCode = 'P566V5', IsActive = true, Family = 'SCR566');
            insert p566;
        }
        User fix = SCRUM566TestFixtures.fixtureUser('v5');
        User geraete = SCRUM566TestFixtures.geraeteUser('v5g');
        Setup s1;
        Setup s2;
        Test.startTest();
        System.runAs(fix) {
            s1 = setupVerbrauch(fix, fix.Id, 'V5a', 10, 5, false);
            s2 = setupVerbrauch(fix, fix.Id, 'V5b', 10, 5, false);
        }
        // Geraet-Stammsatz: Delivered_Device-CUD nur ueber SCRUM564_QM_Manage
        // (565-Disp hat Delivered_Device NUR lesend — gemessen), Einsatz_Geraet-
        // Verknuepfungen ueber 565-Disp-CUD.
        Delivered_Device__c g;
        System.runAs(geraete) {
            g = new Delivered_Device__c(
                Product__c = p566.Id,
                Customer__c = s1.kunde.Id,
                Serial_Number__c = 'SN-566-V5-' + System.now().getTime(),
                Delivery_Date__c = Date.today().addDays(-30));
            insert g;
            insert new Einsatz_Geraet__c(Einsatz__c = s1.einsatz.Id, Geraet__c = g.Id);
            insert new Einsatz_Geraet__c(Einsatz__c = s2.einsatz.Id, Geraet__c = g.Id);
        }
        System.runAs(fix) {
            // Erster Verbrauch (historisch, CreatedDate = jetzt, im 6-Monats-Fenster)
            insert new Verbrauch__c(Einsatz__c = s1.einsatz.Id, Ersatzteil__c = s1.teil.Id,
                Menge__c = 1);

            // Zweiter Verbrauch am GLEICHEN Teil + GLEICHEN Geraet -> Meldung
            List<Verbrauch__c> zweiter = new List<Verbrauch__c>{
                new Verbrauch__c(Einsatz__c = s2.einsatz.Id, Ersatzteil__c = s1.teil.Id,
                    Menge__c = 1)};
            List<String> meldungen = VerbrauchService.checkWiederfehlschlag(zweiter);
            System.assertEquals(1, meldungen.size(),
                'Gleiches Teil am selben Geraet innerhalb 6 Monaten muss gemeldet werden');
            System.assert(meldungen[0].contains('SN-566-V5'),
                'Meldung muss das Geraet (Serial) benennen, war: ' + meldungen[0]);

            // Anderes Teil am selben Geraet -> KEINE Meldung
            Ersatzteil__c anderes = SCRUM566TestFixtures.teil('V5c', 0);
            List<Verbrauch__c> dritter = new List<Verbrauch__c>{
                new Verbrauch__c(Einsatz__c = s2.einsatz.Id, Ersatzteil__c = anderes.Id,
                    Menge__c = 1)};
            System.assertEquals(0, VerbrauchService.checkWiederfehlschlag(dritter).size(),
                'Anderes Teil am selben Geraet ist kein Wiederfehlschlag');
        }
        Test.stopTest();
    }

    @isTest
    static void ak8_zahlungspflichtigSnapshotWartungsvertrag() {
        User fix = SCRUM566TestFixtures.fixtureUser('v6');
        Test.startTest();
        System.runAs(fix) {
            // Kunde OHNE Wartungsvertrag -> zahlungspflichtig.
            // (book() persistiert den Snapshot jetzt fuer JEDEN Verbrauch mit
            // Kunde — Run-3-Fix: Trigger.new ist im After-Insert read-only,
            // deshalb frische Update-sObjects.)
            Setup ohne = setupVerbrauch(fix, fix.Id, 'V6a', 10, 0, false);
            insert new Verbrauch__c(Einsatz__c = ohne.einsatz.Id, Ersatzteil__c = ohne.teil.Id,
                Menge__c = 1);
            System.assertEquals(true,
                [SELECT Zahlungspflichtig__c FROM Verbrauch__c
                  WHERE Einsatz__c = :ohne.einsatz.Id].Zahlungspflichtig__c,
                'Ohne Wartungsvertrag muss der Kunde zahlungspflichtig sein');

            // Kunde MIT Wartungsvertrag -> nicht zahlungspflichtig
            Setup mit = setupVerbrauch(fix, fix.Id, 'V6b', 10, 0, true);
            insert new Verbrauch__c(Einsatz__c = mit.einsatz.Id, Ersatzteil__c = mit.teil.Id,
                Menge__c = 1);
            System.assertEquals(false,
                [SELECT Zahlungspflichtig__c FROM Verbrauch__c
                  WHERE Einsatz__c = :mit.einsatz.Id].Zahlungspflichtig__c,
                'Mit Wartungsvertrag ist der Kunde NICHT zahlungspflichtig (D5/AK8)');
        }
        Test.stopTest();
    }
}
