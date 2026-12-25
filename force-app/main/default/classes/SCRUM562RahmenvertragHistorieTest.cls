/**
 * [SCRUM-562] SCRUM562RahmenvertragHistorieTest — Change-Historie
 * (Design ADR-7, Technischer Abnahme-Check 9): jede Bedingungs-/Stufen-
 * Änderung mit Wer (CreatedBy) / Wann (CreatedDate) / alt / neu sichtbar;
 * der System-Recalc erzeugt KEINE Historiezeilen.
 *
 * House-Pattern SCRUM509DiscountApprovalTest: User+PSA nur in @testSetup,
 * Business-DML in runAs(PS-User).
 */
@isTest
private class SCRUM562RahmenvertragHistorieTest {

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uname = 'scr562_histrep@scr562.example.invalid';
        User rep = new User(ProfileId = p.Id, LastName = 'SCRUM562HistFixture', Alias = 's562his',
            Email = uname, Username = uname, EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin');
        insert rep;
        PermissionSet ps = [SELECT Id FROM PermissionSet
                            WHERE Name = 'SCRUM562_Rahmenvertraege_Sales' LIMIT 1];
        System.assert(ps != null, 'precondition: SCRUM562_Rahmenvertraege_Sales deployed');
        insert new PermissionSetAssignment(AssigneeId = rep.Id, PermissionSetId = ps.Id);
    }

    private static User fixtureUser(String role) {
        // Username MUSS dem @testSetup-Präfix dieser Klasse entsprechen
        // (scr562_volrep/lvlrep/histrep — Drift hier kostete den ersten
        // Testlauf: 'List has no rows for assignment to SObject').
        List<User> found = [SELECT Id FROM User
                            WHERE Username = :('scr562_hist' + role + '@scr562.example.invalid') LIMIT 1];
        System.assert(!found.isEmpty(), 'PRECONDITION: @testSetup fixture user missing');
        return found[0];
    }

    private static List<Rahmenvertrag_Historie__c> history(Id contractId) {
        return [SELECT Feld__c, Alt_Wert__c, Neu_Wert__c, CreatedBy.Id, CreatedDate
                FROM Rahmenvertrag_Historie__c
                WHERE Vertrag__c = :contractId
                ORDER BY CreatedDate, Feld__c];
    }

    // ---------- 9: Vertrags-Bedingungen mit Wer/Wann/alt/neu ----------
    @isTest
    static void contractConditionChangesTrackedWithAttribution() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Hist Contract');
            insert a;
            accountId = a.Id;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = accountId,
                Start_Datum__c = Date.today().addDays(-10),
                Ende_Datum__c = Date.today().addDays(355),
                Zugesagtes_Volumen_EUR__c = 200000);
            insert v;
            contractId = v.Id;
            // Zusage-Erhöhung (Nutzervorlage: "manchmal erhoehen wir die Zusage")
            v.Zugesagtes_Volumen_EUR__c = 250000;
            update v;
            // Termin-Verschiebung: START statt Ende — eine Ende-Erhoehung
            // bei verfehlter Zusage trift das Renewal-Gate (ADR-8, korrekt —
            // eigener Test in GuardTest.renewalGateOnEndeIncrease). Hier geht
            // es um den Historie-Diff, nicht ums Gate.
            v.Start_Datum__c = Date.today().addDays(-5);
            update v;
        }
        System.runAs(rep) {
            List<Rahmenvertrag_Historie__c> rows = history(contractId);
            // 3 Anfangszeilen (alt leer) + 1 Zusage + 1 Ende = 5
            System.assertEquals(5, rows.size(),
                'AC9: initial terms + both changes are each one history row.');
            Boolean sawZusageChange = false;
            Boolean sawEndeChange = false;
            for (Rahmenvertrag_Historie__c h : rows) {
                System.assertEquals(rep.Id, h.CreatedBy.Id,
                    'AC9: CreatedBy attributes the change to the acting user (' + h.Feld__c + ').');
                System.assertNotEquals(null, h.CreatedDate, 'AC9: CreatedDate timestamps the row.');
                if (h.Feld__c == 'Zugesagtes_Volumen_EUR__c' && h.Alt_Wert__c == '200000.00') {
                    sawZusageChange = true;
                    System.assertEquals('250000.00', h.Neu_Wert__c, 'AC9: old and new value visible.');
                }
                if (h.Feld__c == 'Start_Datum__c' && h.Alt_Wert__c != null
                    && h.Neu_Wert__c == Date.today().addDays(-5).format()) {
                    sawEndeChange = true;
                }
            }
            System.assert(sawZusageChange, 'AC9: the volume change row exists with alt/neu.');
            System.assert(sawEndeChange, 'AC9: the start-date change row exists.');
        }
    }

    // ---------- 9: Stufen-Zeilen (Anlage/Aenderung/Löschung) ----------
    @isTest
    static void stufenRowsTracked() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id contractId = null; Id stufeId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Hist Stufe');
            insert a;
            accountId = a.Id;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = accountId,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(300),
                Zugesagtes_Volumen_EUR__c = 100000);
            insert v;
            contractId = v.Id;
            Rahmenvertrag_Stufe__c s = new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id,
                Stufe_Nr__c = 1, Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5);
            insert s;
            stufeId = s.Id;
            // FRISCHER SObject: ein Update auf dem cacheden Insert-Objekt
            // schreibt ALLE gemerkten Felder — inklusive der Master-Detail-
            // Ref Vertrag__c, und deren Schreiben scheitert fuer PS-User
            // (CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY, gemessen Diag2:
            // fieldNames Vertrag__c). Haus-Regel: update fresh sObjects.
            update new Rahmenvertrag_Stufe__c(Id = s.Id, Rabatt_Prozent__c = 8);
            delete s;
        }
        System.runAs(rep) {
            List<Rahmenvertrag_Historie__c> rows = history(contractId);
            // 3 Vertrags-Anfangszeilen + 1 Stufe-Anlage + 1 Aenderung + 1 Loeschung
            System.assertEquals(6, rows.size(),
                'AC9: contract initial rows + stage insert/change/delete rows.');
            Boolean sawInsert = false; Boolean sawChange = false; Boolean sawDelete = false;
            for (Rahmenvertrag_Historie__c h : rows) {
                if (h.Feld__c == 'Stufe 1') {
                    if (h.Alt_Wert__c == null && h.Neu_Wert__c != null
                        && h.Neu_Wert__c.contains('Schwelle 0.00 EUR') && h.Neu_Wert__c.contains('5.00 %')) {
                        sawInsert = true;
                    }
                    if (h.Alt_Wert__c != null && h.Alt_Wert__c.contains('5.00 %')
                        && h.Neu_Wert__c != null && h.Neu_Wert__c.contains('8.00 %')) {
                        sawChange = true;
                    }
                    if (h.Alt_Wert__c != null && h.Neu_Wert__c == null) {
                        sawDelete = true;
                    }
                }
            }
            System.assert(sawInsert, 'AC9: stage creation tracked (alt empty, neu described).');
            System.assert(sawChange, 'AC9: stage change tracked with alt/neu.');
            System.assert(sawDelete, 'AC9: stage deletion tracked (neu empty).');
        }
    }

    // ---------- 9: Recalc erzeugt keine Historiezeilen ----------
    @isTest
    static void recalcProducesNoHistoryRows() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Hist Recalc');
            insert a;
            accountId = a.Id;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = accountId,
                Start_Datum__c = Date.today().addDays(-10),
                Ende_Datum__c = Date.today().addDays(355),
                Zugesagtes_Volumen_EUR__c = 200000);
            insert v;
            contractId = v.Id;
            insert new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 1,
                                              Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5);
            insert new Opportunity(Name = 'V562 hist-deal', AccountId = accountId,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 120000);
        }
        Integer rowsBefore;
        System.runAs(rep) {
            rowsBefore = history(contractId).size(); // 3 Vertrag + 1 Stufe = 4
        }
        // Recalc ändert nur Systemfelder (Erreichtes/Level/Gap/Gefährdung)
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(120000, v.Erreichtes_Volumen_EUR__c,
                'precondition: the recalc actually changed system fields.');
            System.assertEquals(rowsBefore, history(contractId).size(),
                'AC9: the recalc adds NO history rows (system fields are not tracked).');
        }
    }
}
