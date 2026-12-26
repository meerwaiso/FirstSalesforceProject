/**
 * [SCRUM-566] InventurTest (AK9/D4 + Design-Test-Strategie):
 * Snapshot-Differenz zum Erfassungszeitpunkt, Bestaetigungs-Guard (nur
 * Serviceleitung), Korrektur-Buchung erst nach Freigabe, Bewegung WAEHREN
 * der Inventur fuehrt zu keiner falschen Korrektur, nie-unter-null-Schutz.
 */
@isTest
private class SCRUM566InventurTest {

    @isTest
    static void ak9_snapshotDifferenzUndKorrekturErstNachFreigabe() {
        User fix = SCRUM566TestFixtures.fixtureUser('i1');
        User sl = SCRUM566TestFixtures.leitungUser('i1sl');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('I1', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 10, 'WA 10');

            // Inventur anlegen (Laufend) + Position zaehlt 7
            Inventur__c inv = new Inventur__c(Name = 'Inventur Q1 I1', Status__c = 'Laufend');
            insert inv;
            insert new Inventur_Position__c(Inventur__c = inv.Id, Ersatzteil__c = t.Id,
                Gezaehlt__c = 7);

            Inventur_Position__c p = [SELECT System_Menge__c, Differenz__c, Korrektur_Gebucht__c
                                      FROM Inventur_Position__c WHERE Inventur__c = :inv.Id];
            System.assertEquals(10, p.System_Menge__c,
                'Snapshot = ZL-Menge zum Erfassungszeitpunkt');
            System.assertEquals(-3, p.Differenz__c, 'Differenz = Gezaehlt - Snapshot');
            System.assertEquals(false, p.Korrektur_Gebucht__c,
                'Ohne Freigabe wird NICHT korrigiert');
            System.assertEquals(10,
                [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c,
                'Bestand unveraendert vor Freigabe');

            // Nicht-Serviceleitung darf NICHT freigegeben
            Boolean failed = false;
            String msg = '';
            try {
                inv.Status__c = 'Freigegeben';
                update inv;
            } catch (Exception e) {
                failed = true;
                msg = e.getMessage();
            }
            System.assertEquals(true, failed,
                'Bestaetigungs-Guard: fixtureUser (ohne SL-PS) darf nicht freigegeben');
            System.assert(msg.contains('Serviceleitung'),
                'Guard-Meldung muss die Serviceleitung benennen, war: ' + msg);
        }
        // Serviceleitung gibt frei -> Korrektur wird gebucht, Inventur abgeschlossen
        System.runAs(sl) {
            Inventur__c inv = [SELECT Status__c, Bestaetigt_von__c, Bestaetigt_am__c
                               FROM Inventur__c WHERE Name = 'Inventur Q1 I1'];
            inv.Status__c = 'Freigegeben';
            update inv;

            Inventur__c nachher = [SELECT Status__c, Bestaetigt_von__c FROM Inventur__c
                                   WHERE Name = 'Inventur Q1 I1'];
            System.assertEquals('Abgeschlossen', nachher.Status__c,
                'Nach Freigabe + Buchung schliesst die Inventur automatisch');
            System.assertEquals(sl.Id, nachher.Bestaetigt_von__c,
                'Bestaetigung wird auf den freigebenden User gesetzt');
        }
        System.runAs(fix) {
            Ersatzteil__c t = [SELECT Id FROM Ersatzteil__c WHERE Name = 'Teil I1'];
            System.assertEquals(7,
                [SELECT Menge__c FROM Lagerbestand__c
                  WHERE Ersatzteil__c = :t.Id AND Lagerort_Typ__c = 'Zentrallager'].Menge__c,
                'Korrektur bucht die Differenz (-3) auf den dann aktuellen Bestand');
            List<Lagerbewegung__c> bew = [SELECT Bewegungstyp__c, Menge__c
                                          FROM Lagerbewegung__c
                                          WHERE Ersatzteil__c = :t.Id
                                            AND Bewegungstyp__c = 'Inventur_Korrektur'];
            System.assertEquals(1, bew.size(), 'Genau eine Korrekturbewegung');
            System.assertEquals(3, bew[0].Menge__c, 'Korrektur = Betrag der Differenz');
            System.assertEquals(true,
                [SELECT Korrektur_Gebucht__c FROM Inventur_Position__c
                  WHERE Inventur__r.Name = 'Inventur Q1 I1'].Korrektur_Gebucht__c,
                'Position wird als gebucht markiert (Idempotenz)');
        }
        Test.stopTest();
    }

    @isTest
    static void ak9_d4_bewegungWaehrendDerInventurFuehrtNichtZuFalscherKorrektur() {
        // D4: Wird zwischen Erfassung und Freigabe Warenbewegung gebucht, wirkt
        // die Korrektur auf die DANN aktuelle Menge — die Differenz bleibt auf
        // das Gezählte bezogen (kein falscher Reset auf den Snapshot).
        User fix = SCRUM566TestFixtures.fixtureUser('i2');
        User sl = SCRUM566TestFixtures.leitungUser('i2sl');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('I2', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 10, 'WA 10');

            Inventur__c inv = new Inventur__c(Name = 'Inventur I2', Status__c = 'Laufend');
            insert inv;
            // Zaehlung 7 bei Snapshot 10 -> Differenz -3
            insert new Inventur_Position__c(Inventur__c = inv.Id, Ersatzteil__c = t.Id,
                Gezaehlt__c = 7);

            // WAEHREND der Inventur kommt Ware nach: +5 -> ZL jetzt 15
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 5, 'Nachlieferung waehrend Inventur');
            System.assertEquals(15,
                [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c);
        }
        System.runAs(sl) {
            Inventur__c inv = [SELECT Status__c FROM Inventur__c WHERE Name = 'Inventur I2'];
            inv.Status__c = 'Freigegeben';
            update inv;
        }
        System.runAs(fix) {
            // Korrektur bucht -3 auf die aktuelle Menge 15 -> 12, NICHT auf 7.
            Ersatzteil__c t = [SELECT Id FROM Ersatzteil__c WHERE Name = 'Teil I2'];
            System.assertEquals(12,
                [SELECT Menge__c FROM Lagerbestand__c
                  WHERE Ersatzteil__c = :t.Id AND Lagerort_Typ__c = 'Zentrallager'].Menge__c,
                'D4: Korrektur wirkt auf die dann aktuelle Menge (15-3=12)');
        }
        Test.stopTest();
    }

    @isTest
    static void ak9_negativeKorrekturUnterNullBleibtOffen() {
        // Nie-unter-null: Korrektur groesser als der aktuelle Bestand laesst
        // die Position offen (kein Bestand unter null), Meldung an Lager+SL.
        // Haus-MIXED-DML: User (tech) im Systemkontext VOR der Business-DML.
        User fix = SCRUM566TestFixtures.fixtureUser('i3');
        User sl = SCRUM566TestFixtures.leitungUser('i3sl');
        User tech = SCRUM566TestFixtures.mkUser('i3tech', new List<String>{'SCRUM566_Techniker'});
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('I3', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 2, 'WA 2');

            Inventur__c inv = new Inventur__c(Name = 'Inventur I3', Status__c = 'Laufend');
            insert inv;
            // Snapshot 2, gezaehlt 0 -> Differenz -2; danach wird der Bestand
            // per Umlagerung auf 0 gesenkt -> Korrektur -2 waere unter null.
            insert new Inventur_Position__c(Inventur__c = inv.Id, Ersatzteil__c = t.Id,
                Gezaehlt__c = 0);
            Lagerbestand__c van = SCRUM566TestFixtures.vanRow(t.Id, tech.Id);
            SCRUM566TestFixtures.umlagerung(t.Id, zl.Id, van.Id, 2, 'Alles in den Van');
            System.assertEquals(0,
                [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c);
        }
        System.runAs(sl) {
            Inventur__c inv = [SELECT Status__c FROM Inventur__c WHERE Name = 'Inventur I3'];
            inv.Status__c = 'Freigegeben';
            update inv;
        }
        System.runAs(fix) {
            Ersatzteil__c t = [SELECT Id FROM Ersatzteil__c WHERE Name = 'Teil I3'];
            System.assertEquals(0,
                [SELECT Menge__c FROM Lagerbestand__c
                  WHERE Ersatzteil__c = :t.Id AND Lagerort_Typ__c = 'Zentrallager'].Menge__c,
                'Bestand darf NIEMALS unter null fallen');
            // Die Inventur bleibt Freigegeben (Position nicht buchbar -> kein Advance)
            System.assertEquals('Freigegeben',
                [SELECT Status__c FROM Inventur__c WHERE Name = 'Inventur I3'].Status__c,
                'Nicht buchbare Korrektur laesst die Inventur offen');
            System.assertEquals(false,
                [SELECT Korrektur_Gebucht__c FROM Inventur_Position__c
                  WHERE Inventur__r.Name = 'Inventur I3'].Korrektur_Gebucht__c,
                'Position bleibt offen fuer Klaerung');
        }
        Test.stopTest();
    }
}
