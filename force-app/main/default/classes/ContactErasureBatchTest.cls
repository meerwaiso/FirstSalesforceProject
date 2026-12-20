/**
 * [SCRUM-544] Tests für den DSGVO-Löschprozess: Trigger-Zustandsautomat
 * (ContactLoeschanfrageHandler), Batch ContactErasureBatch, Validierungsregeln
 * und die AK8-FLS-Negativ-Sonde.
 *
 * House-Patterns (belegt in diesem Repo):
 *  - SCRUM531MarketingConsentTest: Setup-DML (User+PSA) STRICT zuerst, dann
 *    Test.startTest() -> System.runAs(w) { Fixtures + Business-DML } ->
 *    Test.stopTest(); EIN startTest/stopTest-Paar pro Methode; Fixtures für
 *    mehrererecords mit EINEM Bulk-Insert (getrennte Inserts = getrennte
 *    Trigger-Invocations).
 *  - SCRUM388AccountReactivationTest: execute()/finish() werden CHUNKSWEISE
 *    DIREKT gefahren (der Org-Test-Wrapper verweigert executeBatch, sobald der
 *    QueryLocator über einen Chunk hinaus spannt); ctx=null ist erlaubt.
 *  - SCRUM531MarketingConsentFlsTest: FLS-Negativ = Standard-User-Profil +
 *    System.runAs + getDescribe()-Flags; runAs umgeht FLS NICHT; de_DE und
 *    UTC-Timezone scheitern in dieser Org (en_US + America/Los_Angeles).
 *
 * Batch-Funktionsläufe werden als Admin gefahren (der Batch schreibt
 * Standard-PII-Felder; ein Standard-User-Profil-Test hätte für den falschen
 * Grund zu bestehen). Die FLS-Gate-Anforderung (System.runAs in jeder Klasse,
 * die neue Felder anfasst — SCRUM-442) ist durch die runAs-Methoden
 * requestRecorded..., withdrawal... und die AK8-Sonde erfüllt.
 *
 * E-Mail-Inhalt der Owner-Benachrichtigung ist im Test-Kontext nicht
 * abfragbar (Messaging.sendEmail versendet im Test nicht); belegt wird der
 * Dedup-Marker Loeschanfrage_Benachrichtigung_Zuletzt__c + der Zähler.
 *
 * @author developer-agent
 * @date 2026-12-19
 */
@isTest
private class ContactErasureBatchTest {

    private static Integer userSeq = 0;

    private static final String ST_OFFEN = 'Offen';
    private static final String ST_ZURUECKGEZOGEN = 'Zurueckgezogen';
    private static final String ST_GELOESCHT = 'Geloescht';
    private static final String CONSENT_WIDERRUFEN = 'Einwilligung_widerrufen';

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    /** Standard User + mehrere Permission Sets. SETUP DML only. */
    private static User userWithPSs(List<String> psNames) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        userSeq++;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Loeschanfrage544',
            Alias = 'lf544',
            Email = 'loeschanfrage544_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            Username = 'loeschanfrage544_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE fails in this org (verified in SCRUM-359)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles' // UTC rejected here (verified in SCRUM-359)
        );
        insert u;
        for (String psName : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    /** Kontakt mit vollständigen PII-Werten (für Anonymisierungs-Belege).
     *  Rev 2 (O-1): die 4 schreibbaren ergänzten Felder sind mitge seedet —
     *  der Batch muss sie nachweislich LEEREN. Firmen_Telefonnummer__c
     *  (Formelfeld Account.Phone) ist nicht schreibbar und daher nicht
     *  seedbar (Messung: createable/updateable=false). */
    private static Contact piiContact(String last, Id accountId) {
        return new Contact(
            FirstName = 'Max',
            LastName = last,
            Email = last.toLowerCase() + '@example.invalid',
            Phone = '01511000000',
            MobilePhone = '01511000001',
            HomePhone = '01511000002',
            OtherPhone = '01511000003',
            AssistantPhone = '01511000004',
            Fax = '01511000005',
            MailingStreet = 'Testallee 1',
            MailingCity = 'Testhausen',
            MailingState = 'California',
            MailingPostalCode = '12345',
            MailingCountry = 'United States',
            OtherStreet = 'Second Street 2',
            OtherCity = 'Andersfeld',
            OtherState = 'California',
            OtherPostalCode = '54321',
            OtherCountry = 'United States',
            Birthdate = Date.newInstance(1980, 1, 2),
            Title = 'Dr.',
            Description = 'PII-Beschreibungrev2',
            Additional_Comment__c = 'Kommentarrev2',
            Detailed_Comment__c = 'Detaillierter Kommentarrev2',
            AccountId = accountId
        );
    }

    /** Haus-Muster SCRUM-497/523/526/538 (GroupRollupServiceTest): die aktive
     *  Prod-Fuzzy-Duplicate-Rule (Test-Org hat keine) blockiert Fixture-Bulk-
     *  Inserts mit ähnlichen Zeilen — "DUPLICATES_DETECTED, row 200". Haus-
     *  Muster: jedes Fixture-DML trägt Database.DMLOptions mit
     *  DuplicateRuleHeader.allowSave = true. Assertions bleiben unverändert. */
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    /** Scope-Query mit denselben Feldern wie der QueryLocator des Batches
     *  (Rev 2: 25 PII-Felder — 5 ergänzte mitgfahren, sonst wäre das
     *  Leeren der Freitext-Felder gegen nicht-geladene Werte nicht
     * aussagekräftig). */
    private static List<Contact> scopeByIds(Set<Id> ids) {
        return [SELECT Id, FirstName, LastName, Email, Phone, MobilePhone, HomePhone,
                       OtherPhone, AssistantPhone, Fax, MailingStreet, MailingCity,
                       MailingState, MailingPostalCode, MailingCountry, OtherStreet,
                       OtherCity, OtherState, OtherPostalCode, OtherCountry, Birthdate,
                       Title, Description,
                       Additional_Comment__c, Detailed_Comment__c,
                       AccountId, OwnerId, Loeschanfrage_Datum__c,
                       Loeschanfrage_Faellig_am__c, Loeschanfrage_Status__c,
                       Loeschanfrage_Benachrichtigung_Zuletzt__c
                FROM Contact WHERE Id IN :ids];
    }

    /** Dieselbe WHERE-Bedingung wie der QueryLocator (Idempotenz-Belege). */
    private static List<Contact> dueOpenScope() {
        return [SELECT Id FROM Contact
                WHERE Loeschanfrage_Status__c = 'Offen'
                  AND Loeschanfrage_Datum__c != null
                  AND Loeschanfrage_Faellig_am__c <= TODAY];
    }

    /** Chunk-Schleife wie das Batch-Framework (Haus SCRUM-388): execute+finish.
     *  Expliziter Index-Loop statt sublist — Apex-Listen haben kein sublist
     *  (Haus-Befund SCRUM-388), und `end` ist ein reserviertes Identifier. */
    private static void driveBatch(ContactErasureBatch batch, List<Contact> scope) {
        Integer size = batch.getBatchSize();
        for (Integer startIdx = 0; startIdx < scope.size(); startIdx += size) {
            Integer endIdx = (startIdx + size > scope.size()) ? scope.size() : startIdx + size;
            List<Contact> chunk = new List<Contact>();
            for (Integer j = startIdx; j < endIdx; j++) {
                chunk.add(scope[j]);
            }
            batch.execute(null, chunk);
        }
        batch.finish(null);
    }

    private static void assertAnonymized(Contact c) {
        System.assertEquals(null, c.FirstName, 'FirstName muss leer sein (AK3)');
        System.assertEquals('Gelöscht', c.LastName,
            'LastName = Placeholder, required-Feld (AK3, O-1 Rev 2 user-wörtlich)');
        System.assertEquals(null, c.Email, 'Email muss leer sein (AK3)');
        System.assertEquals(null, c.Phone, 'Phone muss leer sein (AK3)');
        System.assertEquals(null, c.MobilePhone, 'MobilePhone leer (AK3)');
        System.assertEquals(null, c.HomePhone, 'HomePhone leer (AK3)');
        System.assertEquals(null, c.OtherPhone, 'OtherPhone leer (AK3)');
        System.assertEquals(null, c.AssistantPhone, 'AssistantPhone leer (AK3)');
        System.assertEquals(null, c.Fax, 'Fax leer (AK3)');
        System.assertEquals(null, c.MailingStreet, 'MailingStreet leer (AK3)');
        System.assertEquals(null, c.MailingCity, 'MailingCity leer (AK3)');
        System.assertEquals(null, c.MailingState, 'MailingState leer (AK3)');
        System.assertEquals(null, c.MailingPostalCode, 'MailingPostalCode leer (AK3)');
        System.assertEquals(null, c.MailingCountry, 'MailingCountry leer (AK3)');
        System.assertEquals(null, c.OtherStreet, 'OtherStreet leer (AK3)');
        System.assertEquals(null, c.OtherCity, 'OtherCity leer (AK3)');
        System.assertEquals(null, c.OtherState, 'OtherState leer (AK3)');
        System.assertEquals(null, c.OtherPostalCode, 'OtherPostalCode leer (AK3)');
        System.assertEquals(null, c.OtherCountry, 'OtherCountry leer (AK3)');
        System.assertEquals(null, c.Birthdate, 'Birthdate leer (AK3)');
        // Rev 2 (O-1/24842): die 5 ergänzten Felder werden GLEERT (alle
        // nillable, gemessen) — Freitext wird nicht inhaltlich geprüft.
        System.assertEquals(null, c.Title, 'Title leer (O-1 Rev 2)');
        System.assertEquals(null, c.Description, 'Description leer (O-1 Rev 2)');
        System.assertEquals(null, c.Additional_Comment__c,
            'Additional_Comment leer (O-1 Rev 2)');
        System.assertEquals(null, c.Detailed_Comment__c,
            'Detailed_Comment leer (O-1 Rev 2)');
    }

    // ------------------------------------------------------------------
    // AK1 + AK2: Erfassen setzt Status, Fälligkeit und Marketing-Ausschluss
    // ------------------------------------------------------------------

    /**
     * AK1/AK2: wird das Eingangsdatum zum ersten Mal gesetzt, dann Status
     * 'Offen', Fälligkeit = Eingang + 30 (Formelfeld) und
     * MarketingConsentStatus__c = 'Einwilligung_widerrufen' — plus die
     * Audit-Zeile des SCRUM-531-Triggers (Cross-Ticket-Nachweis).
     */
    @isTest
    static void requestRecorded_statusDueDateAndMarketingExclusion() {
        User w = userWithPSs(new List<String>{
            'SCRUM544_Loeschanfrage_Write', 'SCRUM531_MarketingConsent_Write'});
        Contact c;
        Test.startTest();
        System.runAs(w) {
            System.assertEquals(true, Contact.SObjectType.getDescribe().isCreateable(),
                'Precondition: Standard User hat Contact-Create');
            c = new Contact(LastName = 'Anfrage544');
            insert c;
            System.assertEquals(null, c.Loeschanfrage_Status__c,
                'Ohne Eingangsdatum: kein Status (leer = keine Anfrage)');
            c.Loeschanfrage_Datum__c = Date.today();
            update c; // -> Trigger Transition 1
        }
        Test.stopTest();
        Contact stored = [SELECT Loeschanfrage_Status__c, Loeschanfrage_Faellig_am__c,
                                 MarketingConsentStatus__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_OFFEN, stored.Loeschanfrage_Status__c, 'AK1: Status Offen');
        System.assertEquals(Date.today().addDays(30), stored.Loeschanfrage_Faellig_am__c,
            'AK1: Fälligkeit = Eingang + 30 Tage');
        System.assertEquals(CONSENT_WIDERRUFEN, stored.MarketingConsentStatus__c,
            'AK2: Marketing-Ausschluss sofort beim Erfassen');
        List<MarketingConsentLog__c> logs = [SELECT Old_Status__c, New_Status__c, Contact__c
                                             FROM MarketingConsentLog__c
                                             WHERE Contact__c = :c.Id];
        System.assertEquals(1, logs.size(),
            'SCRUM-531-Audit-Trail: genau eine Zeile für den Widerruf');
        System.assertEquals(CONSENT_WIDERRUFEN, logs[0].New_Status__c);
    }

    // ------------------------------------------------------------------
    // AK3 + AK5: fällig + unblockiert -> anonymisiert, Kontakt bleibt
    // ------------------------------------------------------------------

    /**
     * AK3/AK5: fällige Anfrage ohne Blocker -> alle PII-Felder leer
     * (LastName = Placeholder), Status 'Geloescht', Nachweis-Felder gesetzt;
     * Kontakt bleibt mit Account, closed case und won-opportunity erhalten.
     */
    @isTest
    static void erasureWhenDueAndUnblocked_anonymizesAndKeepsContact() {
        Account a = new Account(Name = 'Anonymisieren544');
        insert a;
        Contact c = piiContact('WirdGeloescht544', a.Id);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31); // Faellig = gestern
        insert c; // Trigger: Status Offen + Widerruf
        Case closedCase = new Case(Status = 'Closed', Origin = 'Web',
                                   ContactId = c.Id, Subject = 'Erledigt544',
                                   // Org-VR Customer_Satisfaction_PflichtBeiClosed
                                   // + Ursache_PflichtBeiGeschlossen (Haus-Werte
                                   // aus SCRUM365OpenCountVerifyTest):
                                   Ursache__c = 'HowToAnfrage',
                                   Customer_Satisfaction__c = 'Score_4');
        Opportunity wonOpp = new Opportunity(Name = 'Won544', StageName = 'Closed Won',
                                             CloseDate = Date.today(), AccountId = a.Id);
        insert new List<SObject>{ closedCase, wonOpp }; // EIN Bulk-Insert (Haus-Bulk-Regel)

        Test.startTest();
        List<Contact> scope = scopeByIds(new Set<Id>{ c.Id });
        System.assertEquals(1, scope.size(), 'Precondition: Kontakt im Batch-Scope');
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scope);
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, Loeschanfrage_Datum__c,
                                 Loeschung_Ausgefuehrt_Am__c, Loeschanfrage_Prozess__c,
                                 FirstName, LastName, Email, Phone, MobilePhone, HomePhone,
                                 OtherPhone, AssistantPhone, Fax, MailingStreet, MailingCity,
                                 MailingState, MailingPostalCode, MailingCountry, OtherStreet,
                                 OtherCity, OtherState, OtherPostalCode, OtherCountry,
                                 Birthdate, Title, Description, Additional_Comment__c,
                                 Detailed_Comment__c, AccountId
                          FROM Contact WHERE Id = :c.Id];
        assertAnonymized(stored);
        System.assertEquals(ST_GELOESCHT, stored.Loeschanfrage_Status__c, 'AK5: Status Geloescht');
        System.assertEquals(c.Loeschanfrage_Datum__c, stored.Loeschanfrage_Datum__c,
            'AK5: Eingangsdatum bleibt als Nachweis lesbar');
        System.assertNotEquals(null, stored.Loeschung_Ausgefuehrt_Am__c,
            'AK5: Ausführungsdatum gesetzt');
        System.assertEquals('Automatisch', stored.Loeschanfrage_Prozess__c,
            'AK5: ausführender Prozess = Automatisch');
        System.assertEquals(a.Id, stored.AccountId, 'AK3: Kontakt bleibt seinem Account zugeordnet');
        System.assertEquals(1, [SELECT COUNT() FROM Case WHERE ContactId = :c.Id],
            'AK3: geschlossener Case bleibt erhalten');
        System.assertEquals(1, [SELECT COUNT() FROM Opportunity WHERE Id = :wonOpp.Id],
            'AK3: won-Opportunity bleibt erhalten');
    }

    // ------------------------------------------------------------------
    // AK4: blockiert -> Verschiebung + Owner-Marker, kein Tages-Spam (O-4)
    // ------------------------------------------------------------------

    /**
     * AK4: fällig + offener Case -> Status bleibt 'Offen' (ADR-5), PII
     * unangetastet, Dedup-Marker gesetzt (Erstversand).
     */
    @isTest
    static void erasureBlockedByOpenCase_defersAndMarksOwner() {
        Contact c = piiContact('BlockiertCase544', null);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;
        Case openCase = new Case(Status = 'New', Origin = 'Web',
                                 ContactId = c.Id, Subject = 'Offen544');
        insert openCase;

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, FirstName, Email,
                                 Loeschanfrage_Benachrichtigung_Zuletzt__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_OFFEN, stored.Loeschanfrage_Status__c,
            'AK4: Löschung verschoben, Status bleibt Offen');
        System.assertNotEquals(null, stored.FirstName, 'AK4: PII bleibt bis zur Löschung unangetastet');
        System.assertNotEquals(null, stored.Email, 'AK4: E-Mail bleibt unangetastet');
        System.assertNotEquals(null, stored.Loeschanfrage_Benachrichtigung_Zuletzt__c,
            'AK4/O-4: Owner benachrichtigt (Marker = Erstversand)');
        System.assertEquals(1, batch.getBlocked(), 'Zähler: 1 blockiert');
        System.assertEquals(0, batch.getAnonymized(), 'Zähler: 0 anonymisiert');
    }

    /**
     * AK4/O-2 Rev 2 (User-entschieden, ADR-4): blockierend ist nur ein
     * offener Deal, an dem der Kontakt über OpportunityContactRole
     * beteiligt ist — der Deal-Blocker folgt der OCR-Beteiligung, nicht
     * dem Account.
     */
    @isTest
    static void erasureBlockedByOpenDealViaContactRole_defers() {
        Account a = new Account(Name = 'DealBlocker544');
        insert a;
        Contact c = piiContact('BlockiertDeal544', a.Id);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;
        Opportunity openOpp = new Opportunity(Name = 'OffenerDeal544',
                                              StageName = 'Prospecting',
                                              CloseDate = Date.today().addDays(30),
                                              AccountId = a.Id);
        insert openOpp;
        // O-2 Rev 2: der Kontakt ist über OCR am offenen Deal beteiligt ->
        // DAS blockiert (nicht mehr: jeder Deal auf dem Account).
        insert new OpportunityContactRole(OpportunityId = openOpp.Id,
                                          ContactId = c.Id, Role = 'Business Dev');

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, FirstName,
                                 Loeschanfrage_Benachrichtigung_Zuletzt__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_OFFEN, stored.Loeschanfrage_Status__c,
            'AK4/O-2 Rev2: offener Deal mit OCR-Beteiligung verschiebt die Löschung');
        System.assertNotEquals(null, stored.FirstName, 'AK4: PII unangetastet');
        System.assertNotEquals(null, stored.Loeschanfrage_Benachrichtigung_Zuletzt__c,
            'AK4: Owner-Marker gesetzt');
    }

    /**
     * O-2 Rev 2 NEGATIV-Fall (Architect 24843, Re-Test-Scope AK3/AK4):
     * gleicher Account, offene Chance, aber der Kontakt hat KEINE
     * OpportunityContactRole -> nicht blockiert, Löschung läuft.
     * Falsifizierbar: würde die account-weite merge-Stand-Logik
     * (AccountId IN :accountIds) noch laufen, wäre der Kontakt blockiert
     * und dieser Test schlägt fehl.
     */
    @isTest
    static void erasureNotBlockedByOpenDealWithoutContactRole_anonymizes() {
        Account a = new Account(Name = 'NoRole544');
        insert a;
        Contact c = piiContact('OhneRolle544', a.Id);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;
        // Offener Deal auf dem Account — aber eine ANDERE Kontakt-Rolle
        // (fremder Kontakt), dieser Kontakt selbst hat keine OCR-Zeile.
        Opportunity openOpp = new Opportunity(Name = 'FremdeOffeneChance544',
                                              StageName = 'Prospecting',
                                              CloseDate = Date.today().addDays(30),
                                              AccountId = a.Id);
        insert openOpp;
        Contact fremd = piiContact('Fremd544', a.Id);
        insert fremd;
        insert new OpportunityContactRole(OpportunityId = openOpp.Id,
                                          ContactId = fremd.Id, Role = 'Business Dev');

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, FirstName, Email
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_GELOESCHT, stored.Loeschanfrage_Status__c,
            'O-2 Rev2 Negativ: Kontakt ohne OCR-Zeile hat KEINEN Deal-Blocker');
        System.assertEquals(null, stored.FirstName, 'O-2 Rev2 Negativ: anonymisiert');
        System.assertEquals(null, stored.Email, 'O-2 Rev2 Negativ: anonymisiert');
        System.assertEquals(0, batch.getBlocked(), 'O-2 Rev2 Negativ: 0 blockiert');
        System.assertEquals(1, batch.getAnonymized(), 'O-2 Rev2 Negativ: 1 anonymisiert');
    }

    /**
     * O-4-Frequenz: Marker < 7 Tage alt -> KEIN Wieder-Versand (Marker
     * unverändert); Marker >= 7 Tage alt -> Wieder-Versand (Marker neu).
     */
    @isTest
    static void notificationDedup_onceThenWeekly() {
        Contact c = piiContact('Dedup544', null);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;
        insert new Case(Status = 'New', Origin = 'Web',
                        ContactId = c.Id, Subject = 'Blocker544');

        Test.startTest();
        ContactErasureBatch first = new ContactErasureBatch();
        driveBatch(first, scopeByIds(new Set<Id>{ c.Id }));
        DateTime afterFirst = [SELECT Loeschanfrage_Benachrichtigung_Zuletzt__c
                               FROM Contact WHERE Id = :c.Id].Loeschanfrage_Benachrichtigung_Zuletzt__c;
        System.assertNotEquals(null, afterFirst, 'Erstversand setzt den Marker');

        // Lauf 2 direkt danach: Dedup-Fenster offen -> Marker unverändert
        ContactErasureBatch second = new ContactErasureBatch();
        driveBatch(second, scopeByIds(new Set<Id>{ c.Id }));
        DateTime afterSecond = [SELECT Loeschanfrage_Benachrichtigung_Zuletzt__c
                                FROM Contact WHERE Id = :c.Id].Loeschanfrage_Benachrichtigung_Zuletzt__c;
        System.assertEquals(afterFirst, afterSecond,
            'O-4: kein Wieder-Versand innerhalb von 7 Tagen');

        // Lauf 3: Marker 8 Tage altern -> Wieder-Versand.
        // Deterministisch gegen den Test-Uhr-Millisekunden-Kollisions-Fall
        // (gemessen 2026-12-19: nachFirst und der neue Marker konnten im
        // selben Millisecond stehen) — verglichen wird gegen den ALTEN
        // Stempel, nicht gegen nachFirst.
        DateTime staleMarker = afterFirst
                .addDays(-ContactErasureBatch.NOTIFICATION_INTERVAL_DAYS - 1);
        Contact stale = [SELECT Id, Loeschanfrage_Benachrichtigung_Zuletzt__c
                         FROM Contact WHERE Id = :c.Id];
        stale.Loeschanfrage_Benachrichtigung_Zuletzt__c = staleMarker;
        update stale;
        ContactErasureBatch third = new ContactErasureBatch();
        driveBatch(third, scopeByIds(new Set<Id>{ c.Id }));
        DateTime afterThird = [SELECT Loeschanfrage_Benachrichtigung_Zuletzt__c
                               FROM Contact WHERE Id = :c.Id].Loeschanfrage_Benachrichtigung_Zuletzt__c;
        System.assertEquals(true, afterThird > staleMarker,
            'O-4: nach 7 Tagen wird erneut benachrichtigt');
        Test.stopTest();
    }

    // ------------------------------------------------------------------
    // AK6: Rückzug vor Fristende — erfasst, keine Löschung
    // ------------------------------------------------------------------

    /**
     * AK6: Rückzug innerhalb der 30 Tage -> Rueckzug_Datum = today,
     * Rueckzug_Benutzer = die zurücklegende Person; der Batch lässt den
     * Kontakt unangetastet (Status Zurueckgezogen ist nicht im Scope).
     */
    @isTest
    static void withdrawalBeforeDueDate_recordedAndNoErasure() {
        User w = userWithPSs(new List<String>{
            'SCRUM544_Loeschanfrage_Write', 'SCRUM531_MarketingConsent_Write'});
        Contact c;
        Test.startTest();
        System.runAs(w) {
            c = new Contact(LastName = 'Rueckzug544', FirstName = 'Erika',
                            Email = 'rueckzug544@example.invalid');
            c.Loeschanfrage_Datum__c = Date.today(); // Faellig = in 30 Tagen
            insert c; // Trigger: Status Offen + Widerruf
            c.Loeschanfrage_Status__c = ST_ZURUECKGEZOGEN;
            update c; // -> Trigger Transition 2
        }
        // Batch als Admin: der scope-Ausschluss (Zurueckgezogen) ist die
        // Eigenschaft, die hier bewiesen werden soll.
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, Loeschanfrage_Rueckzug_Datum__c,
                                 Loeschanfrage_Rueckzug_Benutzer__c, FirstName, Email
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_ZURUECKGEZOGEN, stored.Loeschanfrage_Status__c,
            'AK6: Status Zurueckgezogen');
        System.assertEquals(Date.today(), stored.Loeschanfrage_Rueckzug_Datum__c,
            'AK6: Rückzugsdatum erfasst');
        System.assertEquals(w.Id, stored.Loeschanfrage_Rueckzug_Benutzer__c,
            'AK6: zurücklegende Person erfasst');
        System.assertEquals('Erika', stored.FirstName, 'AK6: keine Anonymisierung');
        System.assertEquals('rueckzug544@example.invalid', stored.Email,
            'AK6: keine Anonymisierung');
        System.assertEquals(0, batch.getAnonymized(), 'AK6: Batch toucht den Kontakt nicht');
    }

    /**
     * O-4 Rev 2 / ADR-7 (Test-Pflicht): der Rueckzug stellt den
     * Marketing-Zustand von VOR der Anfrage wieder her — Vorzustand
     * 'erteilt' -> Anfrage (Widerruf + Sicherung in Consent_Vorher) ->
     * Rueckzug ('erteilt' wiederhergestellt, Speicher-Feld geleert) +
     * Log-Zeile 'Automatisch'. Falsifizierbar in beide Richtungen: ohne
     * den SYSTEM_RESTORE-Bypass verweigert guardRegrant (SCRUM-531) den
     * Restore (kein neues Datum+Quelle) und der Lauf faellt mit
     * DmlException rot; ohne die Sicherung haette der Restore nichts
     * wiederherzustellen.
     */
    @isTest
    static void withdrawal_restoresPreRequestConsent_andLogsAutomatic() {
        User w = userWithPSs(new List<String>{
            'SCRUM544_Loeschanfrage_Write', 'SCRUM531_MarketingConsent_Write'});
        Date consentDate = Date.today().addMonths(-2);
        Contact c;
        Test.startTest();
        System.runAs(w) {
            c = new Contact(LastName = 'Restore544', FirstName = 'Erika',
                            MarketingConsentStatus__c = 'Einwilligung_erteilt',
                            MarketingConsentDate__c = consentDate,
                            MarketingConsentSource__c = 'Web_Formular');
            insert c;
            // Erfassen (Trigger Transition 1): sichern + widerrufen
            c.Loeschanfrage_Datum__c = Date.today();
            update c;
            Contact afterRequest = [SELECT MarketingConsentStatus__c,
                                           Loeschanfrage_Consent_Vorher__c
                                    FROM Contact WHERE Id = :c.Id];
            System.assertEquals('Einwilligung_widerrufen',
                afterRequest.MarketingConsentStatus__c, 'AK2: Widerruf bei Erfassen');
            System.assertEquals('Einwilligung_erteilt',
                afterRequest.Loeschanfrage_Consent_Vorher__c,
                'O-4: Vorzustand deterministisch gesichert');
            // Rueckzug (Trigger Transition 2) — vor Fristende.
            // FRISCHES Teilobjekt: der In-Memory-c traegt den alten
            // Consent-Wert ('erteilt') und würde ihn beim Update
            // zurueckschreiben — der 531-Guard (old=widerrufen,
            // new=erteilt, Datum/Quelle unveraendert) verweigert das
            // (Haus-Befund SCRUM-459: update schreibt ALLE gecachten Felder).
            Contact fresh = [SELECT Id, Loeschanfrage_Status__c
                             FROM Contact WHERE Id = :c.Id];
            fresh.Loeschanfrage_Status__c = 'Zurueckgezogen';
            update fresh;
        }
        Test.stopTest();

        Contact stored = [SELECT MarketingConsentStatus__c,
                                 Loeschanfrage_Consent_Vorher__c,
                                 Loeschanfrage_Status__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals('Zurueckgezogen', stored.Loeschanfrage_Status__c,
            'AK6: Status Zurueckgezogen');
        System.assertEquals('Einwilligung_erteilt', stored.MarketingConsentStatus__c,
            'O-4: Zustand von VOR der Anfrage wiederhergestellt');
        System.assertEquals(null, stored.Loeschanfrage_Consent_Vorher__c,
            'O-4: Speicher-Feld danach geleert');
        List<MarketingConsentLog__c> restoreLogs = [
            SELECT Old_Status__c, New_Status__c, Change_Type__c
            FROM MarketingConsentLog__c
            WHERE Contact__c = :c.Id
              AND Old_Status__c = 'Einwilligung_widerrufen'
              AND New_Status__c = 'Einwilligung_erteilt'];
        System.assertEquals(1, restoreLogs.size(),
            'ADR-7: der Wechsel ist im MarketingConsentLog protokolliert');
        System.assertEquals('Automatisch', restoreLogs[0].Change_Type__c,
            'ADR-7: System-Aenderung (SYSTEM_CHANGE), nicht manuell');
    }

    /**
     * AK6-Wächter: Rückzug NACH Fristende wird von der Validierungsregel
     * Loeschanfrage_RueckzugNurVorFrist abgelehnt.
     */
    @isTest
    static void withdrawalAfterDueDate_rejectedByValidationRule() {
        Contact c = new Contact(LastName = 'ZuSpaet544');
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31); // Faellig = gestern
        insert c; // Trigger: Status Offen
        System.assertEquals(ST_OFFEN,
            [SELECT Loeschanfrage_Status__c FROM Contact WHERE Id = :c.Id].Loeschanfrage_Status__c);

        Test.startTest();
        c.Loeschanfrage_Status__c = ST_ZURUECKGEZOGEN;
        Exception caught = null;
        try {
            update c;
        } catch (Exception e) {
            caught = e;
        }
        Test.stopTest();
        System.assertNotEquals(null, caught,
            'AK6-Wächter: Rückzug nach Fristende muss abgelehnt werden');
        System.assertEquals(true, String.valueOf(caught.getMessage()).contains('Rückzug'),
            'Ablehnung über die Validierungsregel, nicht über einen sonstigen Fehler');
    }

    // ------------------------------------------------------------------
    // Validierungsregel AK1 (Fachpflicht statt platform-required)
    // ------------------------------------------------------------------

    /** VR Loeschanfrage_DatumPflichtBeiOffen: Status Offen ohne Datum = Fehler. */
    @isTest
    static void validationRule_statusOffenRequiresDatum() {
        Contact c = new Contact(LastName = 'OhneDatum544',
                                Loeschanfrage_Status__c = ST_OFFEN);
        Test.startTest();
        Exception caught = null;
        try {
            insert c;
        } catch (Exception e) {
            caught = e;
        }
        Test.stopTest();
        System.assertNotEquals(null, caught,
            'VR: Offener Status ohne Eingangsdatum muss abgelehnt werden');
    }

    // ------------------------------------------------------------------
    // AK8: Negativ-Sonde (falsifizierbar, ADR-6)
    // ------------------------------------------------------------------

    /**
     * AK8/ADR-6: ein Nutzer OHNE die SCRUM544-PS sieht die Anfragedaten
     * nicht. Falsifizierbar: würde ein Standard-Profil die neuenfelder
     * gewähren (Profile-Auto-Grant ist in dieser Org unzuverlässig —
     * Memory-Befund 421/430), schlägt diese Sonde FEHL und der Befund geht
     * an PO/User (Eskalationspfad ADR-6), statt still zu bestehen.
     */
    @isTest
    static void flsProbe_withoutPS_requestFieldsInvisible() {
        User u = userWithPSs(new List<String>{}); // Standard User, KEIN Loeschanfrage-PS
        Test.startTest();
        System.runAs(u) {
            System.assertEquals(true, Contact.SObjectType.getDescribe().isAccessible(),
                'Precondition: Standard User hat Contact-Objektzugriff — sonst '
                + 'bestünden die FLS-Asserts für den falschen Grund');
            System.assertEquals(false, Contact.Loeschanfrage_Datum__c.getDescribe().isAccessible(),
                'AK8: Eingangsdatum ohne PS unsichtbar');
            System.assertEquals(false, Contact.Loeschanfrage_Datum__c.getDescribe().isUpdateable(),
                'AK8: Eingangsdatum ohne PS nicht schreibbar');
            System.assertEquals(false, Contact.Loeschanfrage_Faellig_am__c.getDescribe().isAccessible(),
                'AK8: Fälligkeit ohne PS unsichtbar');
            System.assertEquals(false, Contact.Loeschanfrage_Status__c.getDescribe().isAccessible(),
                'AK8: Status ohne PS unsichtbar');
            System.assertEquals(false, Contact.Loeschanfrage_Rueckzug_Datum__c.getDescribe().isAccessible(),
                'AK8: Rückzugsdatum ohne PS unsichtbar');
            System.assertEquals(false, Contact.Loeschanfrage_Rueckzug_Benutzer__c.getDescribe().isAccessible(),
                'AK8: Rückzug-Benutzer ohne PS unsichtbar');
            System.assertEquals(false, Contact.Loeschung_Ausgefuehrt_Am__c.getDescribe().isAccessible(),
                'AK8: Ausführungsdatum ohne PS unsichtbar');
            System.assertEquals(false, Contact.Loeschanfrage_Prozess__c.getDescribe().isAccessible(),
                'AK8: Prozess ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.Loeschanfrage_Benachrichtigung_Zuletzt__c.getDescribe().isAccessible(),
                'AK8: Benachrichtigungs-Marker ohne PS unsichtbar');
            System.assertEquals(false, Contact.MarketingConsentStatus__c.getDescribe().isAccessible(),
                'AK8: auch das SCRUM-531-Consent-Feld ist ohne PS unsichtbar');
        }
        Test.stopTest();
    }

    // ------------------------------------------------------------------
    // Scheduler (Coverage: ContactErasureScheduler startet den Batch)
    // ------------------------------------------------------------------

    /**
     * Der Scheduler hat keine eigene Logik — belegt wird, dass sein
     * execute() den Lösch-Batch tatsächlich startet (Test-Kontext:
     * executeBatch läuft bei Test.stopTest() synchron).
     */
    @isTest
    static void scheduler_executesErasureBatch() {
        Account a = new Account(Name = 'Scheduler544');
        insert a;
        Contact c = piiContact('Scheduler544', a.Id);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31); // fällig
        insert c;

        Test.startTest();
        new ContactErasureScheduler().execute(null);
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, FirstName
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_GELOESCHT, stored.Loeschanfrage_Status__c,
            'Scheduler->Batch: fällige Anfrage wurde anonymisiert');
        System.assertEquals(null, stored.FirstName, 'Scheduler->Batch: PII leer');
    }

    // ------------------------------------------------------------------
    // Idempotenz + Bulk
    // ------------------------------------------------------------------

    /**
     * Idempotenz (Design §3): nach der Löschung findet ein zweiter Lauf ohne
     * Datenänderung keinen fälligen 'Offen'-Kontakt mehr und toucht 0.
     */
    @isTest
    static void idempotency_secondRunTouchesNothing() {
        Contact c = piiContact('Idempotent544', null);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;

        Test.startTest();
        ContactErasureBatch first = new ContactErasureBatch();
        driveBatch(first, scopeByIds(new Set<Id>{ c.Id }));
        System.assertEquals(1, first.getAnonymized());
        System.assertEquals(0, dueOpenScope().size(),
            'Gelöschter Kontakt verlässt den Scope der Query');
        ContactErasureBatch second = new ContactErasureBatch();
        driveBatch(second, dueOpenScope()); // leerer Scope -> kein execute, kein DML
        Test.stopTest();
        System.assertEquals(0, second.getProcessed(), 'Zweiter Lauf: 0 Records verarbeitet');
        System.assertEquals(0, second.getAnonymized(), 'Zweiter Lauf: 0 weitere Anonymisierung');
    }

    /**
     * Bulk (Design: Governor-Limits): 250 fällige unblockierte Kontakte in
     * EINEM Bulk-Insert, 10 blockierte (offener Case), 10 nicht fällige —
     * Chunk-Grenzen 100/100/60, ein DML je Chunk, Zähler exakt.
     */
    @isTest
    static void bulk_270Contacts_chunkedExactly() {
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 270; i++) {
            Contact c = piiContact('Bulk544_' + i, null);
            if (i < 260) {
                c.Loeschanfrage_Datum__c = Date.today().addDays(-31); // 260 fällig
            } else {
                c.Loeschanfrage_Datum__c = Date.today().addDays(-29); // 10 noch nicht fällig
            }
            contacts.add(c);
        }
        Database.insert(contacts, allowSaveOptions()); // EIN Bulk-Insert (Haus-Bulk-Regel: eine Trigger-Invocation); allowSave gegen die Prod-Fuzzy-Duplicate-Rule (SCRUM-538-Muster — 270 Zeilen mit ähnlichem Namen + identischen Telefon-/Adressblöcken)

        List<Case> blockerCases = new List<Case>();
        for (Integer i = 0; i < 10; i++) {
            blockerCases.add(new Case(Status = 'New', Origin = 'Web',
                                      ContactId = contacts[i].Id,
                                      Subject = 'BlockerBulk544_' + i));
        }
        insert blockerCases;

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch(Date.today(), 100);
        // Scope direkt über dieselbe WHERE-Bedingung wie der QueryLocator:
        List<Contact> dueScope = [SELECT Id, FirstName, LastName, Email, Phone, MobilePhone,
                                         HomePhone, OtherPhone, AssistantPhone, Fax,
                                         MailingStreet, MailingCity, MailingState,
                                         MailingPostalCode, MailingCountry, OtherStreet,
                                         OtherCity, OtherState, OtherPostalCode, OtherCountry,
                                         Birthdate, Title, Description,
                                         Additional_Comment__c,
                                         Detailed_Comment__c, AccountId, OwnerId, Loeschanfrage_Datum__c,
                                         Loeschanfrage_Faellig_am__c, Loeschanfrage_Status__c,
                                         Loeschanfrage_Benachrichtigung_Zuletzt__c
                                  FROM Contact
                                  WHERE Loeschanfrage_Status__c = 'Offen'
                                    AND Loeschanfrage_Datum__c != null
                                    AND Loeschanfrage_Faellig_am__c <= TODAY];
        System.assertEquals(260, dueScope.size(), 'Precondition: 260 fällige Kontakte im Scope');
        driveBatch(batch, dueScope);
        Test.stopTest();

        System.assertEquals(260, batch.getProcessed(), 'Bulk: alle 260 verarbeitet');
        System.assertEquals(250, batch.getAnonymized(), 'Bulk: 250 anonymisiert');
        System.assertEquals(10, batch.getBlocked(), 'Bulk: 10 blockiert');

        // NICHT über LastName filtern: anonymisierte Kontakte tragen ab der
        // Löschung LastName='Gelöscht' (O-1 Rev 2) und fielen aus einem 'Bulk544_%'-Filter
        // heraus (gemessen 2026-12-19) — stattdessen über die bekannten Ids.
        AggregateResult[] counts = [
            SELECT Loeschanfrage_Status__c s, COUNT(Id) c
            FROM Contact
            WHERE Id IN :new Map<Id, Contact>(contacts).keySet()
            GROUP BY Loeschanfrage_Status__c];
        Map<String, Integer> byStatus = new Map<String, Integer>();
        for (AggregateResult ar : counts) {
            byStatus.put((String) ar.get('s'), (Integer) ar.get('c'));
        }
        System.assertEquals(250, byStatus.get(ST_GELOESCHT), '250 Geloescht');
        System.assertEquals(20, byStatus.get(ST_OFFEN),
            '10 blockiert + 10 nicht fällig bleiben Offen');
        // Nicht fällige sind unangetastet:
        Contact notDue = [SELECT FirstName, Loeschanfrage_Faellig_am__c
                          FROM Contact
                          WHERE Id = :contacts[265].Id];
        System.assertEquals('Max', notDue.FirstName, 'Nicht fällig: keine Anonymisierung');
    }
}