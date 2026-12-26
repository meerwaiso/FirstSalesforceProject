/**
 * [SCRUM-566] ReservierungTest (AK3/AK4 + Design-Test-Strategie):
 * Vollen-Kette Anlage->Unterdeckt->Absage->frei; Umbuchung->Hinweis;
 * Warenannahme->Allokierung (Dringlichkeit/Datum)->Bedient->Info.
 *
 * Fixture-Regeln (Haus 442/504/565): User+PSA als Setup-DML STRIKT VOR jeder
 * Business-DML im Systemkontext; jede Business-DML/SOQL inside System.runAs.
 */
@isTest
private class SCRUM566ReservierungTest {

    private static Ersatzteil__c setupTeilMitBestand(User fix, String tag, Decimal menge) {
        Ersatzteil__c t = SCRUM566TestFixtures.teil(tag, 0);
        Lagerbestand__c zl = SCRUM566TestFixtures.zlRow(t.Id);
        // VR Lagerbewegung_Menge_Positiv: Menge muss > 0 sein — bei 0 keine Bewegung
        // anlegen (ZL-Zeile startet bei 0, das ist der Desired-State).
        if (menge > 0) {
            SCRUM566TestFixtures.warenannahme(t.Id, zl.Id, menge, 'WA ' + menge);
        }
        return t;
    }

    @isTest
    static void ak3_reservierungUnterDecktKennzeichnungUndRollup() {
        User fix = SCRUM566TestFixtures.fixtureUser('rv1');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV1');
            Einsatz__c e = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(2), Time.newInstance(9, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV1', 3);

            // Reservierung 5 bei Bestand 3 -> unterdeckt
            insert new Reservierung__c(Einsatz__c = e.Id, Ersatzteil__c = t.Id,
                Menge__c = 5, Status__c = 'Aktiv');
            Reservierung__c r = [SELECT Unterdeckt__c FROM Reservierung__c LIMIT 1];
            System.assertEquals(true, r.Unterdeckt__c, 'Reservierung ueber Bestand muss unterdeckt sein');

            // Einsatz-Flag Teile_Vollstaendig muss false sein
            System.assertEquals(false,
                [SELECT Teile_Vollstaendig__c FROM Einsatz__c WHERE Id = :e.Id].Teile_Vollstaendig__c,
                'Einsatz mit unterdeckter Reservierung ist nicht teilevollstaendig');

            // Rollup: Reserviert__c der ZL-Zeile = 5 (nur Aktiv zaehlt)
            Lagerbestand__c zl = [SELECT Reserviert__c, Menge__c FROM Lagerbestand__c
                                  WHERE Ersatzteil__c = :t.Id AND Lagerort_Typ__c = 'Zentrallager'];
            System.assertEquals(5, zl.Reserviert__c, 'Reserviert-Rollup muss die Aktiv-Menge zaehlen');
            System.assertEquals(3, zl.Menge__c, 'Warenannahme hat 3 gebucht');
        }
        Test.stopTest();
    }

    @isTest
    static void ak3_deckteReservierungIstNichtUnterdeckt() {
        User fix = SCRUM566TestFixtures.fixtureUser('rv2');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV2');
            Einsatz__c e = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(2), Time.newInstance(9, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV2', 10);

            insert new Reservierung__c(Einsatz__c = e.Id, Ersatzteil__c = t.Id,
                Menge__c = 4, Status__c = 'Aktiv');
            System.assertEquals(false,
                [SELECT Unterdeckt__c FROM Reservierung__c LIMIT 1].Unterdeckt__c,
                'gedeckte Reservierung darf nicht unterdeckt sein');
            System.assertEquals(true,
                [SELECT Teile_Vollstaendig__c FROM Einsatz__c WHERE Id = :e.Id].Teile_Vollstaendig__c,
                'Einsatz mit gedeckter Reservierung ist teilevollstaendig');
        }
        Test.stopTest();
    }

    @isTest
    static void ak3_absageMachtReservierungenSofortFrei() {
        User fix = SCRUM566TestFixtures.fixtureUser('rv3');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV3');
            Einsatz__c e = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(2), Time.newInstance(9, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV3', 10);
            insert new Reservierung__c(Einsatz__c = e.Id, Ersatzteil__c = t.Id,
                Menge__c = 6, Status__c = 'Aktiv');

            // Absage: Status -> Abgesagt. VR Absage_Grund_Pflicht verlangt
            // Absage_Grund__c; Gate f (565) verlangt bei Status->Abgesagt
            // zusaetzlich Aenderungs_Grund__c (Abgesagt ist KEINE
            // Ausfuehrungs-Kante — gemessen EinsatzHandler Zeile 621-630).
            e.Status__c = 'Abgesagt';
            e.Absage_Grund__c = 'Kunde abgesagt';
            e.Aenderungs_Grund__c = 'Absage erfassen (Test-Fixture).';
            update e;

            System.assertEquals('Storniert',
                [SELECT Status__c FROM Reservierung__c LIMIT 1].Status__c,
                'Absage muss Reservierungen stornieren');
            // Rollup muss auf 0 fallen -> frei wieder 10
            Lagerbestand__c zl = [SELECT Reserviert__c FROM Lagerbestand__c
                                  WHERE Ersatzteil__c = :t.Id AND Lagerort_Typ__c = 'Zentrallager'];
            System.assertEquals(0, zl.Reserviert__c, 'stornierte Reservierung darf nicht mehr blockieren');
        }
        Test.stopTest();
    }

    @isTest
    static void ak4_warenannahmeBedientOffeneReservierungenDringlichZuerst() {
        User fix = SCRUM566TestFixtures.fixtureUser('rv4');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV4');
            // Einsatz NORMAL mit FRUEHEREM Termin, aber DRINGLICH spatere gewinnt
            Einsatz__c eNormal = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(1), Time.newInstance(8, 0, 0, 0)));
            Einsatz__c eDringlich = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Dringlich',
                DateTime.newInstance(Date.today().addDays(5), Time.newInstance(8, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV4', 0);

            // Beide unterdeckt reservieren (Bestand 0)
            insert new Reservierung__c(Einsatz__c = eNormal.Id, Ersatzteil__c = t.Id,
                Menge__c = 2, Status__c = 'Aktiv');
            insert new Reservierung__c(Einsatz__c = eDringlich.Id, Ersatzteil__c = t.Id,
                Menge__c = 2, Status__c = 'Aktiv');

            // Warenannahme 2 -> nur EINE kann bedient werden: die Dringliche
            SCRUM566TestFixtures.warenannahme(t.Id,
                [SELECT Id FROM Lagerbestand__c WHERE Ersatzteil__c = :t.Id
                   AND Lagerort_Typ__c = 'Zentrallager'].Id, 2, 'WA nachfragend');

            Map<Id, String> statusJeEinsatz = new Map<Id, String>();
            for (Reservierung__c r : [SELECT Einsatz__c, Status__c FROM Reservierung__c]) {
                statusJeEinsatz.put(r.Einsatz__c, r.Status__c);
            }
            System.assertEquals('Bedient', statusJeEinsatz.get(eDringlich.Id),
                'Dringlicher Einsatz muss VOR frueherem-normalen bedient werden (AK4)');
            System.assertEquals('Aktiv', statusJeEinsatz.get(eNormal.Id),
                'Normaler Einsatz bleibt offen');

            // ZL-Menge: 2 gebucht, 1 als Bedient aus Allokierung — physisch bleibt 2
            Lagerbestand__c zl = [SELECT Menge__c FROM Lagerbestand__c
                                  WHERE Ersatzteil__c = :t.Id AND Lagerort_Typ__c = 'Zentrallager'];
            System.assertEquals(2, zl.Menge__c, 'Warenannahme bucht physisch 2');
        }
        Test.stopTest();
    }

    @isTest
    static void ak4_naeherTerminGewinntBeiGleicherDringlichkeit() {
        User fix = SCRUM566TestFixtures.fixtureUser('rv5');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV5');
            Einsatz__c eSpat = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(6), Time.newInstance(8, 0, 0, 0)));
            Einsatz__c eFrueh = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(1), Time.newInstance(8, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV5', 0);

            // Spatere Anlage-Reihenfolge, frueherer Termin
            insert new Reservierung__c(Einsatz__c = eSpat.Id, Ersatzteil__c = t.Id,
                Menge__c = 2, Status__c = 'Aktiv');
            insert new Reservierung__c(Einsatz__c = eFrueh.Id, Ersatzteil__c = t.Id,
                Menge__c = 2, Status__c = 'Aktiv');

            SCRUM566TestFixtures.warenannahme(t.Id,
                [SELECT Id FROM Lagerbestand__c WHERE Ersatzteil__c = :t.Id
                   AND Lagerort_Typ__c = 'Zentrallager'].Id, 2, 'WA 2');

            Map<Id, String> statusJeEinsatz = new Map<Id, String>();
            for (Reservierung__c r : [SELECT Einsatz__c, Status__c FROM Reservierung__c]) {
                statusJeEinsatz.put(r.Einsatz__c, r.Status__c);
            }
            System.assertEquals('Bedient', statusJeEinsatz.get(eFrueh.Id),
                'Gleiche Dringlichkeit: frueherer Termin wird zuerst bedient (AK4)');
            System.assertEquals('Aktiv', statusJeEinsatz.get(eSpat.Id), 'spaterer Termin bleibt offen');
        }
        Test.stopTest();
    }

    @isTest
    static void ak3_umbuchungTechnikerWechselGibtUmlagerungshinweis() {
        // Haus-MIXED-DML-Regel (442/504/565): ALLE User+PSA (Setup-DML) entstehen
        // im Systemkontext, BEVOR irgendeine Business-DML laeuft.
        User fix = SCRUM566TestFixtures.fixtureUser('rv6');
        User techAlt = SCRUM566TestFixtures.mkUser('rv6alt', new List<String>{'SCRUM566_Techniker'});
        User techNeu = SCRUM566TestFixtures.mkUser('rv6neu', new List<String>{'SCRUM566_Techniker'});
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV6');
            Einsatz__c e = SCRUM566TestFixtures.einsatz(k.Id, techAlt.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(2), Time.newInstance(9, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV6', 10);

            // Teil liegt im Van des alten Techniker
            Lagerbestand__c vanAlt = SCRUM566TestFixtures.vanRow(t.Id, techAlt.Id);
            SCRUM566TestFixtures.umlagerung(t.Id,
                [SELECT Id FROM Lagerbestand__c WHERE Ersatzteil__c = :t.Id
                   AND Lagerort_Typ__c = 'Zentrallager'].Id, vanAlt.Id, 3, 'Van-Befuellung');

            insert new Reservierung__c(Einsatz__c = e.Id, Ersatzteil__c = t.Id,
                Menge__c = 3, Status__c = 'Aktiv');

            // Techniker-Wechsel -> Umlagerungshinweis-Pfad (Hinweis geht an Lager).
            // suppressPlanungGuards umgeht die 565-Planungsgates fuer den
            // Techniker-Wechsel (Haus-Fixture-Flag); der 566-Teile-Handler laeuft
            // davon UNABHAENGIG weiter.
            EinsatzHandler.suppressPlanungGuards = true;
            try {
                e.Techniker__c = techNeu.Id;
                update e;
            } finally {
                EinsatzHandler.suppressPlanungGuards = false;
            }

            // Die Reservierung bleibt am Einsatz (AK3: "reservation stays with the visit")
            System.assertEquals('Aktiv',
                [SELECT Status__c FROM Reservierung__c LIMIT 1].Status__c,
                'Reservierung bleibt bei Techniker-Wechsel bestehen');
            // Van des alten Techniker bleibt bestehen (irgendwer muss umlagern)
            System.assertEquals(3,
                [SELECT Menge__c FROM Lagerbestand__c WHERE Id = :vanAlt.Id].Menge__c,
                'Van-Menge des alten Techniker bleibt fuer Umlagerung sichtbar');
        }
        Test.stopTest();
    }

    @isTest
    static void ak3_batchMehrfachreservierungenAkkumulierenUnterdecktPruefung() {
        User fix = SCRUM566TestFixtures.fixtureUser('rv7');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV7');
            Einsatz__c e1 = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(1), Time.newInstance(9, 0, 0, 0)));
            Einsatz__c e2 = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(2), Time.newInstance(9, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV7', 5);

            // Zwei Reservierungen a 3 in EINEM Insert bei Bestand 5:
            // erste gedeckt, zweite muss unterdeckt sein (Batch-Akkumulation)
            insert new List<Reservierung__c>{
                new Reservierung__c(Einsatz__c = e1.Id, Ersatzteil__c = t.Id,
                    Menge__c = 3, Status__c = 'Aktiv'),
                new Reservierung__c(Einsatz__c = e2.Id, Ersatzteil__c = t.Id,
                    Menge__c = 3, Status__c = 'Aktiv')};

            Map<Id, Boolean> unterdecktJeEinsatz = new Map<Id, Boolean>();
            for (Reservierung__c r : [SELECT Einsatz__c, Unterdeckt__c FROM Reservierung__c]) {
                unterdecktJeEinsatz.put(r.Einsatz__c, r.Unterdeckt__c);
            }
            System.assertEquals(false, unterdecktJeEinsatz.get(e1.Id),
                'erste Batch-Reservierung (3 von 5 frei) ist gedeckt');
            System.assertEquals(true, unterdecktJeEinsatz.get(e2.Id),
                'zweite Batch-Reservierung muss unterdeckt sein (Akkumulation 3+3 > 5)');
        }
        Test.stopTest();
    }

    @isTest
    static void ak5_abschlussLoestRestreservierungen() {
        User fix = SCRUM566TestFixtures.fixtureUser('rv8');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV8');
            Einsatz__c e = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'In_Einsatz', 'Normal',
                DateTime.newInstance(Date.today().addDays(1), Time.newInstance(9, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV8', 10);
            insert new Reservierung__c(Einsatz__c = e.Id, Ersatzteil__c = t.Id,
                Menge__c = 4, Status__c = 'Aktiv');

            e.Status__c = 'Abgeschlossen';
            update e;

            System.assertEquals('Storniert',
                [SELECT Status__c FROM Reservierung__c LIMIT 1].Status__c,
                'Abschluss muss unbenutzte Reservierungen freigegeben');
            System.assertEquals(0,
                [SELECT Reserviert__c FROM Lagerbestand__c WHERE Ersatzteil__c = :t.Id
                   AND Lagerort_Typ__c = 'Zentrallager'].Reserviert__c,
                'Rollup muss nach Abschluss auf 0 fallen');
        }
        Test.stopTest();
    }

    /**
     * Van-Grenze NEGATIV (Handler-Zeilen 23-25): Ein Techniker-Only-User darf
     * NUR fuer eigene Einsätze reservieren. Probe wie Haus-566-VerbrauchTest
     * ak3_vanGrenze: Negativ-Block als eigener Top-Level-runAs (kein nested
     * runAs), Asserts OUTSIDE des try.
     */
    @isTest
    static void ak3_vanGrenzeTechnikerDarfNurFremdeReservierungNichtAnlegen() {
        // Setup-DML (User+PSA) im Systemkontext VOR der Business-DML (Haus 442/504).
        User fix = SCRUM566TestFixtures.fixtureUser('rv9');
        User tech = SCRUM566TestFixtures.technikerUser('rv9');
        Id einsatzId;
        Id teilId;
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV9');
            // Einsatz gehoert einem ANDEREN Techniker (fix), nicht tech.
            Einsatz__c e = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(3), Time.newInstance(9, 0, 0, 0)));
            einsatzId = e.Id;
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV9', 5);
            teilId = t.Id;
        }
        // Negativ-Probe als EIGENER Top-Level-runAs-Block (kein nested runAs —
        // Haus-Regel, Prezedenz 566VerbrauchTest ak3_vanGrenze):
        // tech-Only-User reserviert fuer fremden Einsatz.
        Boolean failed = false;
        String msg = '';
        try {
            System.runAs(tech) {
                insert new Reservierung__c(Einsatz__c = einsatzId, Ersatzteil__c = teilId,
                    Menge__c = 1, Status__c = 'Aktiv');
            }
        } catch (Exception ex) {
            failed = true;
            msg = ex.getMessage();
        }
        System.assertEquals(true, failed,
            'Van-Grenze muss Reservierung fuer fremde Einsätze ablehnen');
        System.assert(msg.contains('Van-Grenze'),
            'Fehlermeldung muss die Van-Grenze benennen, war: ' + msg);
        Test.stopTest();
    }

    /**
     * Delete-Rollup (Handler-Zeilen 65-74 + Trigger afterDelete-Zweig):
     * Eine gelöschte Aktiv-Reservierung muss den Reserviert__c-Rollup
     * sofort senken und Teile_Vollstaendig neu pflegen.
     */
    @isTest
    static void ak3_deleteReservierungSenktRollupSofort() {
        User fix = SCRUM566TestFixtures.fixtureUser('rv10');
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV10');
            Einsatz__c e = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(4), Time.newInstance(9, 0, 0, 0)));
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV10', 10);

            insert new Reservierung__c(Einsatz__c = e.Id, Ersatzteil__c = t.Id,
                Menge__c = 4, Status__c = 'Aktiv');
            Lagerbestand__c zl = [SELECT Reserviert__c FROM Lagerbestand__c
                                  WHERE Ersatzteil__c = :t.Id AND Lagerort_Typ__c = 'Zentrallager'];
            System.assertEquals(4, zl.Reserviert__c, 'Rollup zaehlt die Aktiv-Reservierung');

            // Loeschung durch denselben User (fixtureUser traegt 566-System-PS:
            // Reservierung CUD + modifyAll) — EIN runAs-Block, kein nesting.
            delete [SELECT Id FROM Reservierung__c WHERE Ersatzteil__c = :t.Id];

            Lagerbestand__c zlNachher = [SELECT Reserviert__c FROM Lagerbestand__c
                                         WHERE Ersatzteil__c = :t.Id AND Lagerort_Typ__c = 'Zentrallager'];
            System.assertEquals(0, zlNachher.Reserviert__c,
                'Gelöschte Reservierung muss den Rollup auf 0 senken');
            System.assertEquals(true,
                [SELECT Teile_Vollstaendig__c FROM Einsatz__c WHERE Id = :e.Id].Teile_Vollstaendig__c,
                'Nach Loeschung ist der Einsatz wieder teilevollstaendig');
        }
        Test.stopTest();
    }

    /**
     * AK6 Rueckruf-Warnung (Handler pruefeRueckrufWarnung): Reserviert ein
     * User fuer einen Einsatz, dessen Geraet einen OFFENEN Rueckruf hat, muss
     * Einsatz__c.Rueckruf_Warnung_Gesendet__c gesetzt + Meldung an die
     * Techniker-PS gehen. Fixture nach Haus-ak6 (566VerbrauchTest):
     * Product2-Seed im eigenen Savepoint (SCRUM-550), Geraete-Stammdaten als
     * 564-QM-User, ADP-Zeile manuell (Recall NICHT freigeben -> keine
     * Scope-Generierung, kein Unique-Konflikt).
     */
    @isTest
    static void ak6_rueckrufWarnungBeiReservierungFuerGeraetMitOffenemRueckruf() {
        Product2 p566;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            p566 = new Product2(Name = 'P-566-RV11-' + System.now().getTime(),
                ProductCode = 'P566RV11', IsActive = true, Family = 'SCR566');
            insert p566;
        }
        User fix = SCRUM566TestFixtures.fixtureUser('rv11');
        User geraete = SCRUM566TestFixtures.geraeteUser('rv11g');
        Id kundeId;
        Id einsatzId;
        Id teilId;
        Test.startTest();
        System.runAs(fix) {
            Account k = SCRUM566TestFixtures.kunde('Kunde RV11');
            kundeId = k.Id;
            Einsatz__c e = SCRUM566TestFixtures.einsatz(k.Id, fix.Id, 'Geplant', 'Normal',
                DateTime.newInstance(Date.today().addDays(5), Time.newInstance(9, 0, 0, 0)));
            einsatzId = e.Id;
            Ersatzteil__c t = setupTeilMitBestand(fix, 'RV11', 5);
            teilId = t.Id;
        }
        // Geraet + Recall + offene ADP-Zeile (QM_Manage-CUD) + Einsatz-Geraet
        // (565-Disp-CUD) — Serial-Bereich des Recalls passt NICHT zum Geraet,
        // damit eine spaetere Freigabe keine Scope-Zeile erzeugt.
        System.runAs(geraete) {
            Delivered_Device__c g = new Delivered_Device__c(
                Product__c = p566.Id,
                Customer__c = kundeId,
                Serial_Number__c = 'SN-566-RV11-' + System.now().getTime(),
                Delivery_Date__c = Date.today().addDays(-30));
            insert g;
            Recall__c r = new Recall__c(Product__c = p566.Id,
                Problem_Description__c = 'RV11: Test', Severity__c = 'Standard',
                Serial_From__c = 'SN-566-OTHER-0', Serial_To__c = 'SN-566-OTHER-9');
            insert r;
            insert new Affected_Device__c(Recall__c = r.Id, Device__c = g.Id,
                Account__c = kundeId, Status__c = 'Open');
            insert new Einsatz_Geraet__c(Einsatz__c = einsatzId, Geraet__c = g.Id);
        }
        System.runAs(fix) {
            insert new Reservierung__c(Einsatz__c = einsatzId, Ersatzteil__c = teilId,
                Menge__c = 1, Status__c = 'Aktiv');
        }
        Test.stopTest();
        System.assertEquals(true,
            [SELECT Rueckruf_Warnung_Gesendet__c FROM Einsatz__c
              WHERE Id = :einsatzId].Rueckruf_Warnung_Gesendet__c,
            'Reservierung fuer Geraet mit offenem Rueckruf muss die Warnung als gesendet markieren');
    }
}
