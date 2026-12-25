/**
 * [SCRUM-565] Vorschlags-Ranking (D3/D4) + Umbuchung bei Ausfall +
 * Sharing-Sync (Vertriebssicht, D8).
 *
 * House-Pattern: User/PSA-Insert AUSSERHALB von runAs, Business-DML
 * INNERHALB; KEIN nested runAs; Test.startTest/stopTest einmal pro
 * Methode; Usernamen mit Zeitstempel (test-hygiene-gate).
 *
 * Abgedeckt:
 *  - Vorschlag nur gueltig/frei/Zeit (Filter: Qualifikation, Abwesenheit,
 *    Konflikt, Restkapazitaet 8h - Dauer - Fahrtpuffer)
 *  - Ranking: kennt Kunde DESC, freie Zeit DESC, Tie-Break User-Id ASC
 *  - Abwesenheit -> Replan-Queueable setzt Status=Zur_Neuplanung,
 *    Techniker=null (PO: "Niemand muss sie suchen")
 *  - Sharing: Read-Share auf Account-Owner (Vertriebssicht)
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
private class SCRUM565VorschlagTest {

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Vorsch565' + tag,
            Alias = 'v565' + tag,
            Email = 'v565' + tag + DateTime.now().getTime() + '@example.invalid',
            Username = 'v565' + tag + DateTime.now().getTime() + '@example.invalid',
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

    // ---- Aura-Entry-Pfade (Coverage-Gate 25.12.: >=75% je Klasse) ----------
    @isTest
    static void testGetVorschlaege_auraEntryUndFehlerPfade() {
        User tech = mkUser('gv');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');
        Date montag = kommenderMontag();

        Einsatz__c geplant;
        System.runAs(tech) {
            Account kunde = new Account(Name = 'Kunde GV 565');
            insert kunde;
            geplant = new Einsatz__c(
                Kunde__c = kunde.Id, Techniker__c = tech.Id, Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11),
                Geschaetzte_Dauer__c = 2);
            insert geplant;
        }

        System.runAs(tech) {
            List<EinsatzVorschlagService.Vorschlag> ergebnis =
                EinsatzVorschlagService.getVorschlaege(geplant.Id);
            System.assert(ergebnis != null, 'getVorschlaege liefert eine Liste.');

            Boolean threwOhneId = false;
            try {
                EinsatzVorschlagService.getVorschlaege(null);
            } catch (AuraHandledException ex) {
                threwOhneId = true;
            }
            System.assert(threwOhneId, 'Ohne EinsatzId: AuraHandledException.');

            Boolean threwUnbekannt = false;
            try {
                EinsatzVorschlagService.getVorschlaege(
                    Einsatz__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');
            } catch (AuraHandledException ex) {
                threwUnbekannt = true;
            }
            System.assert(threwUnbekannt, 'Unbekannter Einsatz: AuraHandledException.');
        }
    }

    @isTest
    static void testGetMeineEinsaetze_technikersichtMitAdresseUndGeraeten() {
        User tech = mkUser('gm');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');
        User disp = mkUser('gmd');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');

        // Product2 + Delivered_Device + Junction braucht Create-Rechte:
        // nur Disposition hat C/E auf Einsatz_Geraet__c (Techniker: nur R).
        System.runAs(disp) {
            Product2 prod = new Product2(Name = 'Pumpe GV 565',
                ProductCode = 'GV565' + DateTime.now().getTime());
            insert prod;
            Account kunde = new Account(
                Name = 'Kunde GM 565',
                ShippingStreet = 'Lindener Str. 1',
                ShippingCity = 'Hannover',
                ShippingPostalCode = '30519',
                Besuch_Anmeldung_Ansprechpartner__c = 'Frau Meyer');
            insert kunde;
            Delivered_Device__c geraet = new Delivered_Device__c(
                Customer__c = kunde.Id, Product__c = prod.Id,
                Serial_Number__c = 'SN-GV-565',
                Delivery_Date__c = Date.today());
            insert geraet;
            Einsatz__c e = new Einsatz__c(
                Kunde__c = kunde.Id, Techniker__c = tech.Id, Status__c = 'Geplant',
                Start_Zeitpunkt__c = DateTime.newInstance(
                    Date.today(), Time.newInstance(9, 0, 0, 0)),
                Ende_Zeitpunkt__c = DateTime.newInstance(
                    Date.today(), Time.newInstance(11, 0, 0, 0)),
                Auftrag_Beschreibung__c = 'Pumpe leckt');
            insert e;
            insert new Einsatz_Geraet__c(Einsatz__c = e.Id, Geraet__c = geraet.Id);
        }

        System.runAs(tech) {
            List<EinsatzVorschlagService.MeineEinsatz> reihe =
                EinsatzVorschlagService.getMeineEinsaetze();
            System.assertEquals(1, reihe.size(), 'Genau der eigene Einsatz von heute.');
            System.assertEquals('SN-GV-565 (Pumpe GV 565)', reihe[0].geraete,
                'Geraete-Zelle: Serial + Produktname.');
            System.assert(reihe[0].adresse.contains('Lindener Str. 1'),
                'Adresse enthaelt Strasse.');
            System.assertEquals('Frau Meyer', reihe[0].ansprechpartner,
                'Ansprechpartner aus Besuch_Anmeldung_Ansprechpartner__c.');
        }
    }

    @isTest
    static void testPruefeZugriff_ohnePs_blockt() {
        User ohnePs = mkUser('gz');
        // Kein grantPs — pruefeZugriff muss AuraHandledException werfen.
        System.runAs(ohnePs) {
            Boolean threw = false;
            try {
                EinsatzVorschlagService.getMeineEinsaetze();
            } catch (AuraHandledException ex) {
                threw = true;
            }
            System.assert(threw, 'User ohne SCRUM565-PS: AuraHandledException.');
        }
    }

    // ---- Ranking D3/D4 -----------------------------------------------------
    @isTest
    static void testRanking_kenntKundenZuerstDannFreieZeitDannId() {
        // Drei Techniker mit PS; Kandidaten-Query im Service laeuft als
        // Admin (Testkontext) - keine runAs noetig fuer den Service-Kern.
        User techA = mkUser('ra');   // kennt Kunde, WENIG Zeit
        User techB = mkUser('rb');   // kennt Kunde NICHT, VIELE Zeit
        User techC = mkUser('rc');   // Tie-Break-Partner von B: gleiche Zeit, kennt NICHT
        grantPs(techA, 'SCRUM565_Einsatz_Techniker');
        grantPs(techB, 'SCRUM565_Einsatz_Techniker');
        grantPs(techC, 'SCRUM565_Einsatz_Techniker');
        // Fixture-User: legt Account/Qualifikation/Einsatz an (Disposition-PS
        // hat C auf alle drei). MIXED_DML-Regel (gemessen 25.12., Probe R1-R5):
        // nach PSA kein Non-Setup-DML ausserhalb von runAs.
        User fix = mkUser('rf');
        grantPs(fix, 'SCRUM565_Einsatz_Disposition');

        Date montag = kommenderMontag();
        Account kunde;
        System.runAs(fix) {
            kunde = new Account(Name = 'Kunde Ranking 565');
            insert kunde;

            // A hat eine gueltige Qualifikation UND kennt den Kunden
            // (abgeschlossener Einsatz frueher) - aber wenig freie Zeit (7h).
            insert new Techniker_Qualifikation__c(
                Techniker__c = techA.Id, Qualifikation__c = 'Schaltschrank',
                Gueltig_Bis__c = montag.addDays(30));
            insert new Techniker_Qualifikation__c(
                Techniker__c = techB.Id, Qualifikation__c = 'Schaltschrank',
                Gueltig_Bis__c = montag.addDays(30));
            insert new Techniker_Qualifikation__c(
                Techniker__c = techC.Id, Qualifikation__c = 'Schaltschrank',
                Gueltig_Bis__c = montag.addDays(30));

            // Frueherer abgeschlossener Einsatz von A fuer diesen Kunden.
            insert new Einsatz__c(
                Kunde__c = kunde.Id, Techniker__c = techA.Id,
                Status__c = 'Abgeschlossen',
                Start_Zeitpunkt__c = tagUm(montag.addDays(-14), 9),
                Ende_Zeitpunkt__c = tagUm(montag.addDays(-14), 10));

            // A: 7h gebuchter Einsatz am Zieltag (freie Zeit = 8-7-0 = 1h).
            insert new Einsatz__c(
                Kunde__c = kunde.Id, Techniker__c = techA.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 8),
                Ende_Zeitpunkt__c = tagUm(montag, 15),
                Geschaetzte_Dauer__c = 7);
        }

        // B und C: frei (8h). Neuer Einsatz: 1h Dauer -> beide passen.
        List<EinsatzVorschlagService.Vorschlag> ergebnis =
            EinsatzVorschlagService.berechneVorschlaege(
                kunde.Id, tagUm(montag, 16), tagUm(montag, 17), 1, 'Schaltschrank');

        System.assertEquals(3, ergebnis.size(),
            'Ranking: alle drei Techniker sind Kandidaten (gleiche Qualifikation, frei).');
        // 1. A: kennt den Kunden (DESC winsh ueber die freie Zeit).
        System.assertEquals(techA.Id, ergebnis[0].userId,
            'Ranking D3: "kennt den Kunden" steht ueber der freien Zeit.');
        System.assertEquals(true, ergebnis[0].kenntKunden, 'A kennt den Kunden.');
        // 2./3.: B und C gleiche freie Zeit -> Tie-Break User-Id AUFSTEIGEND
        // (Id-Ordnung ist NICHT Erstellungsordnung - Design-Wortlaut).
        List<Id> idsZweiDrei = new List<Id>{ ergebnis[1].userId, ergebnis[2].userId };
        List<Id> erwartet = new List<Id>{ techB.Id < techC.Id ? techB.Id : techC.Id,
                                          techB.Id < techC.Id ? techC.Id : techB.Id };
        System.assertEquals(erwartet, idsZweiDrei,
            'Ranking D3: Tie-Break User-Id aufsteigend.');
        for (Integer i = 0; i < ergebnis.size(); i++) {
            System.assertEquals(i + 1, ergebnis[i].rank, 'rank-Feld befuellt (1-basiert).');
        }
    }

    @isTest
    static void testFilter_abgelaufeneQualifikationNichtVorgeschlagen() {
        User tech = mkUser('fq');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');
        User fix = mkUser('ff');
        grantPs(fix, 'SCRUM565_Einsatz_Disposition');
        Date montag = kommenderMontag();
        Account kunde;
        System.runAs(fix) {
            kunde = new Account(Name = 'Kunde Filter 565');
            insert kunde;
            // Qualifikation endet VOR dem Einsatztag -> nie vorschlagen.
            insert new Techniker_Qualifikation__c(
                Techniker__c = tech.Id, Qualifikation__c = 'Schaltschrank',
                Gueltig_Bis__c = montag.addDays(-1));
        }

        List<EinsatzVorschlagService.Vorschlag> ergebnis =
            EinsatzVorschlagService.berechneVorschlaege(
                kunde.Id, tagUm(montag, 9), tagUm(montag, 10), 1, 'Schaltschrank');
        System.assertEquals(0, ergebnis.size(),
            'Filter: Techniker mit abgelaufener Qualifikation wird nie vorgeschlagen.');
    }

    @isTest
    static void testFilter_keinPlatzAmTag() {
        User tech = mkUser('kp');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');
        User fix = mkUser('kf');
        grantPs(fix, 'SCRUM565_Einsatz_Disposition');
        Date montag = kommenderMontag();
        Account k1;
        Account k2;
        System.runAs(fix) {
            k1 = new Account(Name = 'Kunde Platz 1');
            k2 = new Account(Name = 'Kunde Platz 2');
            insert new List<Account>{ k1, k2 };
            insert new Techniker_Qualifikation__c(
                Techniker__c = tech.Id, Qualifikation__c = 'Schaltschrank',
                Gueltig_Bis__c = montag.addDays(30));
            // 8h-Ganzer Einsatz -> Restkapazitaet 0 (minus Fahrtpuffer) -> kein Platz.
            insert new Einsatz__c(
                Kunde__c = k1.Id, Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 8),
                Ende_Zeitpunkt__c = tagUm(montag, 16),
                Geschaetzte_Dauer__c = 8);
        }

        List<EinsatzVorschlagService.Vorschlag> ergebnis =
            EinsatzVorschlagService.berechneVorschlaege(
                k2.Id, tagUm(montag, 17), tagUm(montag, 18), 1, 'Schaltschrank');
        System.assertEquals(0, ergebnis.size(),
            'Filter D4: ohne Restkapazitaet wird nie vorgeschlagen.');
    }

    // ---- Umbuchung bei Ausfall (Replan) -------------------------------------
    @isTest
    static void testAusfall_replanQueueableSetztZurNeuplanung() {
        User disp = mkUser('rd');
        grantPs(disp, 'SCRUM565_Einsatz_Disposition');
        // Absence__c-Create (Haus-SCRUM536): SCRUM457_AbsenceWrite.
        grantPs(disp, 'SCRUM457_AbsenceWrite');
        User tech = mkUser('rt');
        grantPs(tech, 'SCRUM565_Einsatz_Techniker');
        Date montag = kommenderMontag();
        Account kunde;
        Einsatz__c geplant;
        System.runAs(disp) {
            kunde = new Account(Name = 'Kunde Replan 565');
            insert kunde;
            geplant = new Einsatz__c(
                Kunde__c = kunde.Id, Techniker__c = tech.Id,
                Status__c = 'Geplant',
                Start_Zeitpunkt__c = tagUm(montag, 9),
                Ende_Zeitpunkt__c = tagUm(montag, 11));
            insert geplant;
        }

        // Krankheit: Absence im Fenster des Einsatztags. Der Trigger
        // (EinsatzAbsenceTrigger) enqueuet den Replan-Job; er laeuft in
        // Test.startTest/stopTest synchron. Insert INS runAs (MIXED-DML-Regel,
        // gemessen Probe R1-R5: nach PSA kein Non-Setup-DML ausserhalb runAs).
        // HAUS-REGEL: genau EIN startTest/stopTest-Paar pro Methode.
        Test.startTest();
        System.runAs(disp) {
            insert new Absence__c(
                Absent_User__c = tech.Id,
                Start__c = montag,
                End__c = montag.addDays(1));
        }
        Test.stopTest();

        Einsatz__c nachher = [SELECT Id, Status__c, Techniker__c FROM Einsatz__c WHERE Id = :geplant.Id];
        System.assertEquals('Zur_Neuplanung', nachher.Status__c,
            'Ausfall: der Einsatz verschwindet nicht still, er geht in die Neuplanungsliste.');
        System.assertEquals(null, nachher.Techniker__c,
            'Ausfall: der Einsatz bleibt nicht bei jemandem, der nicht da ist.');
    }

    // ---- Sharing-Sync (Vertriebssicht, D8) ----------------------------------
    @isTest
    static void testSharing_readShareAufAccountOwner() {
        // Owner des Accounts = Test-User (Vertriebler); Einsatz wird von
        // Admin angelegt -> nach Insert existiert ein Read-Share auf den
        // Account-Owner.
        User vertreter = mkUser('sh');
        Account kunde = new Account(Name = 'Kunde Sharing 565', OwnerId = vertreter.Id);
        insert kunde;
        Date montag = kommenderMontag();

        insert new Einsatz__c(
            Kunde__c = kunde.Id,
            Status__c = 'Geplant',
            Start_Zeitpunkt__c = tagUm(montag, 9),
            Ende_Zeitpunkt__c = tagUm(montag, 11));

        List<Einsatz__Share> shares = [
            SELECT UserOrGroupId, AccessLevel, RowCause
            FROM Einsatz__Share
            WHERE ParentId IN (SELECT Id FROM Einsatz__c WHERE Kunde__c = :kunde.Id)
        ];
        Boolean ownerShare = false;
        for (Einsatz__Share s : shares) {
            if (s.UserOrGroupId == vertreter.Id && s.AccessLevel == 'Read') {
                ownerShare = true;
            }
        }
        System.assert(ownerShare,
            'D8: Vertrieb sieht die Einsaetze seiner Kunden ueber Apex-Read-Shares.');
    }
}
