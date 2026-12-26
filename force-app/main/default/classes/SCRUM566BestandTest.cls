/**
 * [SCRUM-566] BestandTest (AK1/AK2/AK7 + Design-Test-Strategie):
 * Bewegungen, Never-below-zero (inkl. schnellfolgender Buchungen), Immutabilität
 * (update/delete addError), Gegenbuchung, Eindeutigkeit, Mindestmeldung-Idempotenz,
 * Letzte_Bewegung__c-Rollup.
 *
 * Fixture-Regeln (Haus 442/504/565): User+PSA als Setup-DML STRIKT VOR jeder
 * Business-DML im Systemkontext; jede Business-DML/SOQL inside System.runAs.
 */
@isTest
private class SCRUM566BestandTest {

    @isTest
    static void ak2_warenannahmeUndUmlagerung_buchenBestand() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw1');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde BW1');
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW1', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            Lagerbestand__c van = SCRUM566TestFixtures.vanRow(t.Id, fix.Id);

            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 7, 'Warenannahme Test');
            System.assertEquals(7, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c,
                'Warenannahme muss ZL-Bestand um 7 buchen');

            SCRUM566TestFixtures.umlagerung(t.Id, zl.Id, van.Id, 7, 'Umlagerung Test');
            System.assertEquals(0, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c,
                'ZL muss nach Umlagerung 0 haben');
            System.assertEquals(7, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :van.Id].Menge__c,
                'Van muss 7 nach Umlagerung haben');
        }
        Test.stopTest();
    }

    /**
     * [SCRUM-566][Tester] AK1-Teilaspekt (Architect-Notiz 1, Kommentar 25117):
     * Auslauf-Teil mit Nachfolger -> Nachfolger bleibt persistiert/sichtbar und
     * der Restbestand bleibt ueber eine Bewegung buchbar.
     */
    @isTest
    static void ak1_auslaufTeilMitNachfolger_restbestandBuchbar() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw12');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c neu = SCRUM566TestFixtures.teil('BW12N', 0);
            Ersatzteil__c alt = SCRUM566TestFixtures.teil('BW12A', 0);
            update new Ersatzteil__c(Id = alt.Id, Auslauf__c = true, Nachfolger__c = neu.Id);

            // Restbestand bleibt buchbar: Warenannahme +5 auf das Auslauf-Teil.
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(alt.Id);
            SCRUM566TestFixtures.warenannahme(alt.Id, zl.Id, 5, 'Restbestand nach Auslauf');
            System.assertEquals(5, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c,
                'Restbestand eines Auslauf-Teils muss ueber Bewegung buchbar bleiben (AK1)');

            // Nachfolger-Hinweis persistiert am alten Teil.
            Ersatzteil__c readBack = [SELECT Auslauf__c, Nachfolger__c FROM Ersatzteil__c WHERE Id = :alt.Id];
            System.assertEquals(true, readBack.Auslauf__c, 'Auslauf-Kennung muss gesetzt sein');
            System.assertEquals(neu.Id, readBack.Nachfolger__c,
                'Nachfolger-Verweis muss am Auslauf-Teil erhalten bleiben (AK1)');
        }
        Test.stopTest();
    }

    @isTest
    static void ak2_neverBelowZero_bewegungWirdAbgelehnt() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw2');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW2', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            Lagerbestand__c van = SCRUM566TestFixtures.vanRow(t.Id, fix.Id);
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 3, 'WA nur 3');

            // Schneller aufeinanderfolgende Buchung: 5 von 3 -> muss scheitern,
            // Bestand bleibt 3 (AK2 never-below-zero).
            Boolean failed = false;
            try {
                SCRUM566TestFixtures.umlagerung(t.Id, zl.Id, van.Id, 5, 'zu viel');
            } catch (Exception e) {
                failed = true;
            }
            System.assert(failed, 'Bewegung ueber Bestand muss die Transaktion werfen (AK2)');
            System.assertEquals(3, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c,
                'Bestand darf nach fehlgeschlagener Bewegung nicht geaendert sein');
            System.assertEquals(0, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :van.Id].Menge__c,
                'Van darf nicht teilweise gebucht worden sein');
        }
        Test.stopTest();
    }

    @isTest
    static void ak2_bewegungIstUnveraenderlich_updateUndDeleteFehlschlagen() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw3');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW3', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 5, 'WA 5');

            Lagerbewegung__c b = [SELECT Id, Menge__c, Grund__c FROM Lagerbewegung__c LIMIT 1];
            b.Menge__c = 99;
            Boolean updateFailed = false;
            try { update b; } catch (Exception e) { updateFailed = true; }
            System.assert(updateFailed, 'Lagerbewegung darf nicht geaendert werden (AK2)');

            Boolean deleteFailed = false;
            try { delete b; } catch (Exception e) { deleteFailed = true; }
            System.assert(deleteFailed, 'Lagerbewegung darf nicht geloescht werden (AK2)');

            System.assertEquals(5, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c,
                'Bestand muss 5 geblieben sein');
        }
        Test.stopTest();
    }

    @isTest
    static void ak2_gegenbuchungKorrigiertFehlerbuchung() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw4');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW4', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            Lagerbestand__c van = SCRUM566TestFixtures.vanRow(t.Id, fix.Id);
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 10, 'WA 10');
            // Fehlbuchung: zu viel umgelagert
            SCRUM566TestFixtures.umlagerung(t.Id, zl.Id, van.Id, 10, 'Fehlbuchung 10');
            // Gegenbuchung: zurueck
            SCRUM566TestFixtures.umlagerung(t.Id, van.Id, zl.Id, 10, 'Gegenbuchung');
            System.assertEquals(10, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id].Menge__c,
                'Gegenbuchung muss Bestand wiederherstellen');
            System.assertEquals(0, [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :van.Id].Menge__c,
                'Van muss wieder 0 sein');
        }
        Test.stopTest();
    }

    @isTest
    static void ak1_nummerEindeutigCaseInsensitive() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw5');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t1 = SCRUM566TestFixtures.teil('BW5', 0);
            Boolean dupFailed = false;
            try {
                insert new Ersatzteil__c(Nummer__c = t1.Nummer__c.toUpperCase(), Name = 'Dup');
            } catch (Exception e) {
                dupFailed = true;
            }
            System.assert(dupFailed, 'Teilenummer muss case-insensitive eindeutig sein (AK1)');

            // Batch-Doppelt
            Boolean batchFailed = false;
            String neu = SCRUM566TestFixtures.teilNummer('BATCH');
            try {
                insert new List<Ersatzteil__c>{
                    new Ersatzteil__c(Nummer__c = neu, Name = 'A'),
                    new Ersatzteil__c(Nummer__c = neu, Name = 'B')};
            } catch (Exception e) {
                batchFailed = true;
            }
            System.assert(batchFailed, 'Batch-Doppelteilenamen muessen scheitern (AK1)');
        }
        Test.stopTest();
    }

    @isTest
    static void ak2_direktEditVonMengeWirdAbgelehnt() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw6');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW6', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 4, 'WA 4');

            Lagerbestand__c z = [SELECT Id, Menge__c FROM Lagerbestand__c WHERE Id = :zl.Id];
            z.Menge__c = 100;
            Boolean failed = false;
            try { update z; } catch (Exception e) { failed = true; }
            System.assert(failed, 'Menge darf nicht per Direkt-Edit geaendert werden (AK2)');
        }
        Test.stopTest();
    }

    @isTest
    static void ak2_neuerBestandStartetBeiNull() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw7');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW7', 0);
            Boolean failed = false;
            try {
                insert new Lagerbestand__c(Ersatzteil__c = t.Id,
                    Lagerort_Typ__c = 'Zentrallager', Menge__c = 50);
            } catch (Exception e) {
                failed = true;
            }
            System.assert(failed, 'Neuer Bestand muss bei 0 starten (AK2)');
        }
        Test.stopTest();
    }

    @isTest
    static void ak2_eindeutigkeitTeilOrtTechniker() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw8');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW8', 0);
            SCRUM566TestFixtures.zlRow(t.Id);
            Boolean failed = false;
            try {
                insert new Lagerbestand__c(Ersatzteil__c = t.Id,
                    Lagerort_Typ__c = 'Zentrallager', Menge__c = 0);
            } catch (Exception e) {
                failed = true;
            }
            System.assert(failed, 'Zweite ZL-Zeile fuer gleiches Teil muss scheitern');
        }
        Test.stopTest();
    }

    @isTest
    static void ak7_mindestmeldungFeuertEinMalUndResetBeiAuffuellung() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw9');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW9', 5); // Mindestmenge 5
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            // Bestand 10 -> frei 10 >= 5: keine Meldung
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 10, 'WA 10');
            System.assertEquals(false,
                [SELECT Mindestmeldung_Ausgeloest__c FROM Ersatzteil__c WHERE Id = :t.Id]
                    .Mindestmeldung_Ausgeloest__c, 'bei adequatem Bestand keine Meldung');

            // Verbrauch 8 -> frei 2 < 5 -> Flag true
            Lagerbestand__c van = SCRUM566TestFixtures.vanRow(t.Id, fix.Id);
            SCRUM566TestFixtures.umlagerung(t.Id, zl.Id, van.Id, 8, 'Umlagerung 8');
            System.assertEquals(true,
                [SELECT Mindestmeldung_Ausgeloest__c FROM Ersatzteil__c WHERE Id = :t.Id]
                    .Mindestmeldung_Ausgeloest__c, 'Unterschreiten muss Flag setzen');

            // Weiterer Verbrauch (frei bleibt unter 5): Flag bleibt true (Idempotenz)
            SCRUM566TestFixtures.umlagerung(t.Id, van.Id, zl.Id, 1, 'Rueckuebertragung 1');
            System.assertEquals(true,
                [SELECT Mindestmeldung_Ausgeloest__c FROM Ersatzteil__c WHERE Id = :t.Id]
                    .Mindestmeldung_Ausgeloest__c, 'Flag darf nicht zurueckfallen');

            // Auffuellung auf 10 -> Flag zurueck
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 8, 'Auffuellung');
            System.assertEquals(false,
                [SELECT Mindestmeldung_Ausgeloest__c FROM Ersatzteil__c WHERE Id = :t.Id]
                    .Mindestmeldung_Ausgeloest__c, 'Auffuellung muss Flag zuruecksetzen');
        }
        Test.stopTest();
    }

    @isTest
    static void ak7_letzteBewegungRollupAuchBeiSystemBuchung() {
        User fix = SCRUM566TestFixtures.fixtureUser('bw10');
        Test.startTest();
        System.runAs(fix) {
            Ersatzteil__c t = SCRUM566TestFixtures.teil('BW10', 0);
            Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, 5, 'WA 5');
            System.assertNotEquals(null,
                [SELECT Letzte_Bewegung__c FROM Ersatzteil__c WHERE Id = :t.Id].Letzte_Bewegung__c,
                'Letzte_Bewegung__c muss nach Bewegung gesetzt sein');
        }
        Test.stopTest();
    }
}
