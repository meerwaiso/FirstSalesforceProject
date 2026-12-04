/**
 * [SCRUM-504] Read-Seite: SCRUM504LastContactController (Widget + Liste) gegen
 * die Acceptance-Kriterien AC2/AC5/AC6/AC7/AC8 + Datenfelder/Kanal-Labels.
 *
 * Fixture-Regeln wie in SCRUM504LastContactTest (Setup-DML strikt vor Business-
 * DML; alles Feld-beziehende unter demselben runAs-User — Haus 442/418/483).
 */
@isTest
private class SCRUM504AttentionListTest {

    private static User closer = null;

    private static void initCloser(String tag) {
        closer = SCRUM504TestFixtures.rollupUser(tag);
    }

    private static Account newAccountUnderCloser(String name, Date contactDate, Boolean inactive) {
        Account a = new Account(Name = name, Last_Contact_Date__c = contactDate, Is_Inactive__c = inactive);
        System.runAs(closer) { insert a; }
        return a;
    }

    private static Map<String, Object> listAsCloser() {
        Map<String, Object> m;
        System.runAs(closer) { m = SCRUM504LastContactController.getAttentionList(); }
        return m;
    }

    private static Map<String, Object> lastContactAsCloser(Id accountId) {
        Map<String, Object> m;
        System.runAs(closer) { m = SCRUM504LastContactController.getLastContact(String.valueOf(accountId)); }
        return m;
    }

    private static List<Map<String, Object>> rowsOf(Map<String, Object> out) {
        return (List<Map<String, Object>>) out.get('rows');
    }

    /** Date.today() unter derselben Perspektive wie der Controller unter Test
     *  (runAs closer). Gemessen 2026-12-05: Test-Rumpf (Europe/Berlin) und
     *  runAs-Controller (America/Los_Angeles) koennen einen Tag auseinander-
     *  liegen — Grenz-Tests duerfen das nicht ausschlachten. */
    private static Date closerToday() {
        Date d;
        System.runAs(closer) { d = Date.today(); }
        return d;
    }

    // ---------------------------------------------------------------- AC2 Grenzen

    @isTest
    static void ac2_boundary_exactly90No_91Yes_neverYes() {
        initCloser('ac2');
        Account d90 = newAccountUnderCloser('TEST-504-AC2-90', closerToday().addDays(-90), false);
        Account d91 = newAccountUnderCloser('TEST-504-AC2-91', closerToday().addDays(-91), false);
        Account never = newAccountUnderCloser('TEST-504-AC2-NEVER', null, false);

        Map<String, Object> out = listAsCloser();
        System.assertEquals('OK', out.get('status'), 'Status OK');
        // TEMPORAERE DEBUG-INSTRUMENTIERUNG (2026-12-05): bei Fehlschlag zeigt
        // die Meldung die gelisteten Zeilen UND die gespeicherten Werte aller
        // drei Konten (Datum + Is_Inactive__c) — Aufklaerung der Count-Differenz.
        String dbg = 'listed=[';
        for (Map<String, Object> r : rowsOf(out)) {
            dbg += r.get('name') + '|d=' + r.get('date') + '|days=' + r.get('daysSince') + ' ';
        }
        dbg += '] stored=[';
        List<Id> probeIds = new List<Id>{ d90.Id, d91.Id, never.Id };
        System.runAs(closer) {
            for (Account a : [SELECT Name, Last_Contact_Date__c, Is_Inactive__c
                              FROM Account WHERE Id IN :probeIds ORDER BY Name]) {
                dbg += a.Name + '|d=' + a.Last_Contact_Date__c + '|inact=' + a.Is_Inactive__c + ' ';
            }
        }
        dbg += ']';
        System.assertEquals(2, (Integer) out.get('count'),
            'AC2: genau 90 Tage = kein Handlungsbedarf; 91 + nie-kontaktiert = ja :: ' + dbg);
        Set<String> ids = new Set<String>();
        for (Map<String, Object> r : rowsOf(out)) {
            ids.add(String.valueOf(r.get('accountId')));
        }
        System.assert(ids.contains(String.valueOf(d91.Id)), 'AC2: 91 Tage in der Liste');
        System.assert(ids.contains(String.valueOf(never.Id)), 'AC2: nie-kontaktiert in der Liste');
        System.assert(!ids.contains(String.valueOf(d90.Id)), 'AC2: genau 90 Tage NICHT in der Liste');

        System.assertEquals(false, lastContactAsCloser(d90.Id).get('needsAttention'),
            'AC2: Widget — genau 90 Tage = kein Handlungsbedarf');
        System.assertEquals(true, lastContactAsCloser(d91.Id).get('needsAttention'),
            'AC2: Widget — 91 Tage = Handlungsbedarf');
        System.assertEquals(true, lastContactAsCloser(never.Id).get('needsAttention'),
            'AC2: Widget — nie-kontaktiert = Handlungsbedarf');
    }

    // ---------------------------------------------------------------- AC5 Eigenes Kundenstock

    @isTest
    static void ac5_foreignAccount_notInList() {
        initCloser('ac5');
        User other = SCRUM504TestFixtures.rollupUser('ac5o');
        Account mine = new Account(Name = 'TEST-504-AC5-MINE');
        System.runAs(closer) { insert mine; }
        Account foreign = new Account(Name = 'TEST-504-AC5-FOREIGN', OwnerId = other.Id);
        System.runAs(other) { insert foreign; }

        Map<String, Object> out = listAsCloser();
        System.assertEquals('OK', out.get('status'));
        System.assertEquals(1, (Integer) out.get('count'), 'AC5: nur der eigene Kundenstock');
        List<Map<String, Object>> rows = rowsOf(out);
        System.assertEquals(String.valueOf(mine.Id), String.valueOf(rows[0].get('accountId')),
            'AC5: das eigene (nie-kontaktierte) Konto ist die eine Zeile');
    }

    // ---------------------------------------------------------------- AC7 Inaktive raus

    @isTest
    static void ac7_inactiveAccount_neverInList() {
        initCloser('ac7');
        newAccountUnderCloser('TEST-504-AC7-INACT', null, true);
        Account active = newAccountUnderCloser('TEST-504-AC7-ACT', Date.today().addDays(-95), false);

        Map<String, Object> out = listAsCloser();
        System.assertEquals(1, (Integer) out.get('count'),
            'AC7: inaktives Konto nie in der Liste, aktives altes schon');
        List<Map<String, Object>> rows = rowsOf(out);
        System.assertEquals(String.valueOf(active.Id), String.valueOf(rows[0].get('accountId')));
    }

    // ---------------------------------------------------------------- AC6 Sortierung

    @isTest
    static void ac6_sorting_neverFirst_dateAsc_nameTie() {
        initCloser('ac6');
        // Bewusst in falscher Reihenfolge angelegt — die Sortierung muss sie ordnen.
        Account never = newAccountUnderCloser('TEST-504-AC6-Never', null, false);
        Account d120 = newAccountUnderCloser('TEST-504-AC6-D120', closerToday().addDays(-120), false);
        Account tieZ = newAccountUnderCloser('TEST-504-AC6-ZTie', closerToday().addDays(-91), false);
        Account d95 = newAccountUnderCloser('TEST-504-AC6-D95', closerToday().addDays(-95), false);
        Account tieA = newAccountUnderCloser('TEST-504-AC6-ATie', closerToday().addDays(-91), false);

        Map<String, Object> out = listAsCloser();
        System.assertEquals(5, (Integer) out.get('count'), 'AC6: alle fünf in der Liste');
        List<Map<String, Object>> rows = rowsOf(out);
        List<String> order = new List<String>();
        for (Map<String, Object> r : rows) {
            order.add(String.valueOf(r.get('accountId')));
        }
        List<Id> expected = new List<Id>{ never.Id, d120.Id, d95.Id, tieA.Id, tieZ.Id };
        List<String> expectedStr = new List<String>();
        for (Id e : expected) { expectedStr.add(String.valueOf(e)); }
        System.assertEquals(expectedStr, order,
            'AC6: nie-kontaktiert zuerst, dann Datum aufsteigend, Gleichstand Name aufsteigend');

        System.assertEquals(null, rows[0].get('daysSince'), 'AC6: nie-kontaktiert → daysSince null');
        System.assertEquals(120, (Integer) rows[1].get('daysSince'), 'AC6: daysSince = vergangene Tage');
        System.assertEquals(95, (Integer) rows[2].get('daysSince'), 'AC6: daysSince');
        System.assertEquals(91, (Integer) rows[3].get('daysSince'), 'AC6: daysSince (Tie)');
        System.assertEquals(91, (Integer) rows[4].get('daysSince'), 'AC6: daysSince (Tie)');
    }

    // ---------------------------------------------------------------- AC8 FLS-Wand

    @isTest
    static void ac8_userWithoutPS_getsNoAccess() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User plain = new User(
            ProfileId = p.Id, LastName = 'NoPs504', Alias = 'nps504',
            Email = 'nps504_' + stamp + '@example.invalid',
            Username = 'nps504_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert plain; // Setup-DML allein in dieser Methode → kein MIXED_DML

        Map<String, Object> widget;
        Map<String, Object> listOut;
        System.runAs(plain) {
            widget = SCRUM504LastContactController.getLastContact('001500000000001');
            listOut = SCRUM504LastContactController.getAttentionList();
        }
        System.assertEquals('NO_ACCESS', widget.get('status'), 'AC8: Widget — Wand statt halbleerer Antwort');
        System.assertEquals('NO_ACCESS', listOut.get('status'), 'AC8: Liste — Wand');
    }

    // ---------------------------------------------------------------- Datenfelder / Labels

    @isTest
    static void getLastContact_dataFieldsAndChannelLabels() {
        initCloser('lc');
        Account accCall = newAccountUnderCloser('TEST-504-LC-CALL', Date.today().addDays(-5), false);
        System.runAs(closer) {
            update new Account(Id = accCall.Id, Last_Contact_Channel__c = 'Call', Last_Contact_By__c = 'Hans');
        }
        Map<String, Object> call = lastContactAsCloser(accCall.Id);
        System.assertEquals('OK', call.get('status'));
        System.assertEquals(false, call.get('neverContacted'), 'Daten vorhanden → nie-kontaktiert false');
        System.assertEquals(false, call.get('needsAttention'), '5 Tage her = kein Handlungsbedarf');
        System.assertEquals('Anruf', call.get('channelLabel'), 'Label Call = Anruf');
        System.assertEquals('Hans', call.get('byName'), 'von = Textfeld-Wert');
        String iso = (String) call.get('date');
        System.assertEquals(10, iso.length(), 'ISO-Format yyyy-mm-dd');
        System.assertEquals('-', iso.substring(4, 5), 'ISO-Trennzeichen');

        Account accEmail = newAccountUnderCloser('TEST-504-LC-MAIL', Date.today().addDays(-95), false);
        System.runAs(closer) {
            update new Account(Id = accEmail.Id, Last_Contact_Channel__c = 'Email');
        }
        Map<String, Object> mail = lastContactAsCloser(accEmail.Id);
        System.assertEquals('E-Mail', mail.get('channelLabel'), 'Label Email = E-Mail');
        System.assertEquals(true, mail.get('needsAttention'), '95 Tage her = Handlungsbedarf');

        Account accMeeting = newAccountUnderCloser('TEST-504-LC-MEET', Date.today().addDays(-92), false);
        System.runAs(closer) {
            update new Account(Id = accMeeting.Id, Last_Contact_Channel__c = 'Meeting');
        }
        System.assertEquals('Termin', lastContactAsCloser(accMeeting.Id).get('channelLabel'),
            'Label Meeting = Termin');
    }

    @isTest
    static void getLastContact_neverContacted() {
        initCloser('lcn');
        Account a = newAccountUnderCloser('TEST-504-LCN', null, false);
        Map<String, Object> out = lastContactAsCloser(a.Id);
        System.assertEquals('OK', out.get('status'));
        System.assertEquals(true, out.get('neverContacted'), 'AC3: nie kontaktiert');
        System.assertEquals(true, out.get('needsAttention'), 'AC2: nie kontaktiert = Handlungsbedarf');
        System.assertEquals(null, out.get('date'), 'kein Datum');
        System.assertEquals(null, out.get('channel'), 'kein Kanal');
        System.assertEquals(null, out.get('channelLabel'), 'kein Kanal-Label');
        System.assertEquals(null, out.get('byName'), 'kein von');
    }

    @isTest
    static void getLastContact_notFound() {
        initCloser('lcf');
        Map<String, Object> out = lastContactAsCloser('001500000000001');
        System.assertEquals('NOT_FOUND', out.get('status'), 'Unbekannter/unsichtbarer Account → NOT_FOUND');
    }
}
