/**
 * [SCRUM-544] Unabhängige Regression des DSGVO-Löschprozesses — je
 * Akzeptanzkriterium eine Methode (AK1–AK6 + AK8-Negativ). Autor:
 * tester-agent; Beleg-Autor der Developer-Suite (ContactErasureBatchTest)
 * ist separater Nachweis, dieser Lauf ist eigenständig (Architect-Review
 * 2026-12-19: „Die Apex-Suite ist Beleg, kein Test").
 *
 * Haus-Patterns (belegt, siehe docs/SCRUM-544-notizen.md):
 *  - execute()/finish() chunkweise DIREKT gefahren (Org-Wrapper verweigert
 *    executeBatch, sobald der QueryLocator über einen Chunk spannt) —
 *    SCRUM388AccountReactivationTest.
 *  - FLS-Negativ = System.runAs + getDescribe()-Flags; runAs umgeht FLS
 *    NICHT; User-Insert nur mit en_US + America/Los_Angeles —
 *    SCRUM531MarketingConsentFlsTest / SCRUM-359.
 *  - geschlossener Case braucht Ursache__c + Customer_Satisfaction__c
 *    (Org-VRs, Haus-Werte aus SCRUM365OpenCountVerifyTest).
 *  - EIN Bulk-Insert für Mehrfach-Fixtures; EIN startTest/stopTest-Paar
 *    pro Methode; Setup-DML (User) STRICT vor startTest.
 *
 * AK8 läuft in einer EIGENEN Klasse (SCRUM544FlsNegativTest): synthetischer
 * Standard-User IM Test angelegt (kein SeeAllData, kein fester Username in
 * SOQL — das CI-Hygiene-Gate scripts/test-hygiene-gate.py verbietet beides,
 * org-abhaengige Tests liessen das Prod-Org-Drift-Gate rot). runAs ohne PS
 * assert alle 8 Anfrage-Felder + Consent-Feld als weder accessible noch
 * updateable (Negativ-Teil, AK8); das DoD-Positivpaar gewaehrt
 * SCRUM544_Loeschanfrage_Write und assert die Gegenrichtung. Ob echte
 * Benutzer das PS tragen ist Release-Readback (scripts/fls-check.sh), kein
 * Test. Details: docs/SCRUM-544-notizen.md (CI-Hygiene-Gate-Befund).
 *
 * @author tester-agent
 * @date 2026-12-19
 */
@isTest
private class SCRUM544LoeschanfrageRegressionTest {

    private static Integer userSeq = 0;

    private static final String ST_OFFEN = 'Offen';
    private static final String ST_ZURUECKGEZOGEN = 'Zurueckgezogen';
    private static final String ST_GELOESCHT = 'Geloescht';
    private static final String CONSENT_WIDERRUFEN = 'Einwilligung_widerrufen';

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    /** User mit den SCRUM544-PS (Erfasser-Rolle). SETUP-DML only. */
    private static User userMitPS() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        userSeq++;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Regression544',
            Alias = 'rg544',
            Email = 'regression544_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            Username = 'regression544_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;
        for (String psName : new List<String>{
                'SCRUM544_Loeschanfrage_Write', 'SCRUM531_MarketingConsent_Write' }) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    /** Kontakt mit vollständigen PII-Werten (Anonymisierungs-Belege).
     *  Rev 2 (O-1/24842): die 4 schreibbaren ergänzten Felder sind mitge
     *  seedet; Firmen_Telefonnummer__c ist ein Formelfeld (nicht
     *  schreibbar, Messung 2026-12-19) und daher nicht seedbar. */
    private static Contact piiContact(String last, Id accountId) {
        return new Contact(
            FirstName = 'Max',
            LastName = last,
            Email = last.toLowerCase() + '@example.invalid',
            Phone = '01511000101',
            MobilePhone = '01511000102',
            HomePhone = '01511000103',
            OtherPhone = '01511000104',
            AssistantPhone = '01511000105',
            Fax = '01511000106',
            MailingStreet = 'Regressenstraße 1',
            MailingCity = 'Testhausen',
            MailingState = 'Testbundesland',
            MailingPostalCode = '54321',
            MailingCountry = 'Deutschland',
            OtherStreet = 'Zweitweg 2',
            OtherCity = 'Andersfeld',
            OtherState = 'Testbundesland 2',
            OtherPostalCode = '12345',
            OtherCountry = 'Deutschland',
            Birthdate = Date.newInstance(1979, 12, 24),
            Title = 'Prof.',
            Description = 'PII-Rev2-Regression',
            Additional_Comment__c = 'Reg544Zusatz',
            Detailed_Comment__c = 'Reg544Detail',
            AccountId = accountId
        );
    }

    /** Scope-Query mit denselben Feldern wie der QueryLocator des Batches
     *  (Rev 2: 24 schreibbare PII-Felder; Firmen_Telefonnummer__c ist ein
     *  nicht schreibbares Formelfeld und bleibt outside). */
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

    /** Chunk-Schleife wie das Batch-Framework (Haus SCRUM-388). */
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

    private static void assertPiiAnonymisiert(Contact c) {
        System.assertEquals(null, c.FirstName, 'AK3: FirstName muss leer sein');
        System.assertEquals('Gelöscht', c.LastName,
            'AK3: LastName = Placeholder (required-Feld, O-1 Rev 2 user-wörtlich)');
        System.assertEquals(null, c.Email, 'AK3: Email leer');
        System.assertEquals(null, c.Phone, 'AK3: Phone leer');
        System.assertEquals(null, c.MobilePhone, 'AK3: MobilePhone leer');
        System.assertEquals(null, c.HomePhone, 'AK3: HomePhone leer');
        System.assertEquals(null, c.OtherPhone, 'AK3: OtherPhone leer');
        System.assertEquals(null, c.AssistantPhone, 'AK3: AssistantPhone leer');
        System.assertEquals(null, c.Fax, 'AK3: Fax leer');
        System.assertEquals(null, c.MailingStreet, 'AK3: MailingStreet leer');
        System.assertEquals(null, c.MailingCity, 'AK3: MailingCity leer');
        System.assertEquals(null, c.MailingState, 'AK3: MailingState leer');
        System.assertEquals(null, c.MailingPostalCode, 'AK3: MailingPostalCode leer');
        System.assertEquals(null, c.MailingCountry, 'AK3: MailingCountry leer');
        System.assertEquals(null, c.OtherStreet, 'AK3: OtherStreet leer');
        System.assertEquals(null, c.OtherCity, 'AK3: OtherCity leer');
        System.assertEquals(null, c.OtherState, 'AK3: OtherState leer');
        System.assertEquals(null, c.OtherPostalCode, 'AK3: OtherPostalCode leer');
        System.assertEquals(null, c.OtherCountry, 'AK3: OtherCountry leer');
        System.assertEquals(null, c.Birthdate, 'AK3: Birthdate leer');
        // Rev 2 (O-1/24842): die 4 schreibbaren ergänzten Felder werden GLEERT
        // (alle nillable, gemessen) — Freitext nicht inhaltlich geprüft.
        System.assertEquals(null, c.Title, 'O-1 Rev2: Title leer');
        System.assertEquals(null, c.Description, 'O-1 Rev2: Description leer');
        System.assertEquals(null, c.Additional_Comment__c,
            'O-1 Rev2: Additional_Comment leer');
        System.assertEquals(null, c.Detailed_Comment__c,
            'O-1 Rev2: Detailed_Comment leer');
    }

    // ------------------------------------------------------------------
    // AK1: Anfrage erfasst -> Eingangsdatum, Status Offen, Fälligkeit +30
    // ------------------------------------------------------------------

    @isTest
    static void ac1_anfrageErfasst_statusOffenUndFaelligkeitPlus30() {
        Contact c = new Contact(LastName = 'Ak1Regression544');
        Test.startTest();
        c.Loeschanfrage_Datum__c = Date.today();
        insert c; // Trigger Transition 1
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Datum__c, Loeschanfrage_Status__c,
                                 Loeschanfrage_Faellig_am__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(Date.today(), stored.Loeschanfrage_Datum__c,
            'AK1: Eingangsdatum gespeichert');
        System.assertEquals(ST_OFFEN, stored.Loeschanfrage_Status__c,
            'AK1: Status beginnt als Offen');
        System.assertEquals(Date.today().addDays(30), stored.Loeschanfrage_Faellig_am__c,
            'AK1: Fälligkeit = Eingang + 30 Tage');
    }

    // ------------------------------------------------------------------
    // AK2: Anfrage existiert -> Kontakt ab jetzt für Marketing ausgeschlossen
    // ------------------------------------------------------------------

    @isTest
    static void ac2_anfrageSetztMarketingAusschlussSofort() {
        User w = userMitPS(); // Erfasser braucht Consent-Schreib-FLS (531-Trigger)
        Contact c;
        Test.startTest();
        System.runAs(w) {
            // Vorzustand: erteilte Einwilligung (VR 531 verlangt Datum+Quelle —
            // Haus-Werte aus SCRUM531MarketingConsentExpiryTest)
            c = new Contact(LastName = 'Ak2Regression544',
                            MarketingConsentStatus__c = 'Einwilligung_erteilt',
                            MarketingConsentDate__c = Date.today(),
                            MarketingConsentSource__c = 'Web_Formular');
            insert c;
            c.Loeschanfrage_Datum__c = Date.today();
            update c; // -> Widerruf
        }
        Test.stopTest();

        Contact stored = [SELECT MarketingConsentStatus__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(CONSENT_WIDERRUFEN, stored.MarketingConsentStatus__c,
            'AK2: erteilte Einwilligung wird durch die Anfrage sofort widerrufen');
    }

    // ------------------------------------------------------------------
    // AK3: 30 Tage vergangen, kein Blocker -> PII weg, Kontakt bleibt
    // ------------------------------------------------------------------

    @isTest
    static void ac3_faelligOhneBlocker_anonymisiertKontaktBleibt() {
        Account a = new Account(Name = 'Ak3Regression544');
        insert a;
        Contact c = piiContact('Ak3WirdGeloescht', a.Id);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31); // Fälligkeit = gestern
        insert c;
        // Beziehungs-Nachweis: geschlossener Case + gewonnene Chance bleiben
        Case closedCase = new Case(Status = 'Closed', Origin = 'Web',
                                   ContactId = c.Id, Subject = 'Ak3Erledigt',
                                   Ursache__c = 'HowToAnfrage',
                                   Customer_Satisfaction__c = 'Score_4');
        Opportunity wonOpp = new Opportunity(Name = 'Ak3Won', StageName = 'Closed Won',
                                             CloseDate = Date.today(), AccountId = a.Id);
        insert new List<SObject>{ closedCase, wonOpp };

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT FirstName, LastName, Email, Phone, MobilePhone, HomePhone,
                                 OtherPhone, AssistantPhone, Fax, MailingStreet, MailingCity,
                                 MailingState, MailingPostalCode, MailingCountry, OtherStreet,
                                 OtherCity, OtherState, OtherPostalCode, OtherCountry,
                                 Birthdate, Title, Description, Additional_Comment__c,
                                 Detailed_Comment__c, AccountId, OwnerId
                          FROM Contact WHERE Id = :c.Id];
        assertPiiAnonymisiert(stored);
        System.assertEquals(a.Id, stored.AccountId,
            'AK3: Kontakt bleibt seinem Account zugeordnet');
        System.assertEquals(1, [SELECT COUNT() FROM Case WHERE ContactId = :c.Id],
            'AK3: Fall bleibt erhalten');
        System.assertEquals(1, [SELECT COUNT() FROM Opportunity WHERE Id = :wonOpp.Id],
            'AK3: Chance bleibt erhalten');
        System.assertEquals(1, batch.getAnonymized(), 'AK3: genau 1 anonymisiert');
        System.assertEquals(0, batch.getBlocked(), 'AK3: nichts blockiert');
    }

    // ------------------------------------------------------------------
    // AK4: fällig + offener Case/Deal -> Löschung verschoben, Owner-Marker
    // ------------------------------------------------------------------

    @isTest
    static void ac4_faelligMitOffenemCase_verschobenUndOwnerMarkiert() {
        Contact c = piiContact('Ak4CaseBlocker', null);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;
        insert new Case(Status = 'New', Origin = 'Web',
                        ContactId = c.Id, Subject = 'Ak4Offen');

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, FirstName, Email,
                                 Loeschanfrage_Benachrichtigung_Zuletzt__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_OFFEN, stored.Loeschanfrage_Status__c,
            'AK4: Status bleibt Offen (Löschung verschoben, ADR-5)');
        System.assertNotEquals(null, stored.FirstName,
            'AK4: PII bleibt bis zur Löschung unangetastet');
        System.assertNotEquals(null, stored.Email, 'AK4: Email unangetastet');
        System.assertNotEquals(null, stored.Loeschanfrage_Benachrichtigung_Zuletzt__c,
            'AK4: Owner-Benachrichtigung (Dedup-Marker = Erstversand)');
        System.assertEquals(1, batch.getBlocked(), 'AK4: 1 blockiert');
        System.assertEquals(0, batch.getAnonymized(), 'AK4: 0 anonymisiert');
    }

    @isTest
    static void ac4b_faelligMitOffenerChanceUeberContactRole_verschoben() {
        Account a = new Account(Name = 'Ak4bDealBlocker');
        insert a;
        Contact c = piiContact('Ak4bDealBlocker', a.Id);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;
        insert new Opportunity(Name = 'Ak4bOffeneChance', StageName = 'Prospecting',
                               CloseDate = Date.today().addDays(30), AccountId = a.Id);
        // O-2 Rev 2 (24842): blockierend ist nur ein Deal, an dem der
        // Kontakt über OpportunityContactRole beteiligt ist — die
        // account-weite Lesart des Merge-Stands kippt hiermit.
        Opportunity o = [SELECT Id FROM Opportunity WHERE Name = 'Ak4bOffeneChance' LIMIT 1];
        insert new OpportunityContactRole(OpportunityId = o.Id, ContactId = c.Id,
                                          Role = 'Business Dev');

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, FirstName,
                                 Loeschanfrage_Benachrichtigung_Zuletzt__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_OFFEN, stored.Loeschanfrage_Status__c,
            'AK4/O-2 Rev2: offener Deal MIT OCR-Beteiligung verschiebt die Löschung');
        System.assertNotEquals(null, stored.FirstName, 'AK4: PII unangetastet');
        System.assertNotEquals(null, stored.Loeschanfrage_Benachrichtigung_Zuletzt__c,
            'AK4: Owner-Marker gesetzt');
    }

    /**
     * AK4/O-2 Rev 2 — Negativ-Fall: GLEICHER Account, gleiche offene
     * Chance, aber der Kontakt ist NICHT über OpportunityContactRole
     * beteiligt -> nicht blockiert, wird anonymisiert. Falsifizierbar in
     * beide Richtungen: die account-weite Merge-Stand-Lesart würde
     * blockieren (Assert rot), und ein versehentlicher OCR-Treffer auf
     * den Scope-Kontakt würde den Negativ-Fall ebenfalls rot machen.
     */
    @isTest
    static void ac4c_faelligOhneContactRole_wirdAnonymisiert() {
        Account a = new Account(Name = 'Ak4cNichtBeteiligt');
        insert a;
        Contact c = piiContact('Ak4cNichtBeteiligt', a.Id);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;
        insert new Opportunity(Name = 'Ak4cOffeneChance', StageName = 'Prospecting',
                               CloseDate = Date.today().addDays(30), AccountId = a.Id);
        // Ein FREMDER Kontakt auf demselben Account traegt die OCR-Zeile.
        Contact fremd = piiContact('Ak4cFremd', a.Id);
        insert fremd;
        Opportunity o = [SELECT Id FROM Opportunity WHERE Name = 'Ak4cOffeneChance' LIMIT 1];
        insert new OpportunityContactRole(OpportunityId = o.Id, ContactId = fremd.Id,
                                          Role = 'Business Dev');

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, FirstName, Email,
                                 Loeschung_Ausgefuehrt_Am__c
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_GELOESCHT, stored.Loeschanfrage_Status__c,
            'AK4/O-2 Rev2: Kontakt OHNE OCR-Beteiligung wird anonymisiert');
        // Loeschung_Ausgefuehrt_Am__c ist ein DateTime-Feld (Org-Messung) —
        // Vergleich gegen Date.today() schlägt fehl; der Batch setzt
        // DateTime.now(). Beweis: nicht-null (wie im merge-Stand ac5).
        System.assertNotEquals(null, stored.Loeschung_Ausgefuehrt_Am__c,
            'AK4: Nachweis gesetzt');
        System.assertEquals(1, batch.getAnonymized(), 'AK4: 1 anonymisiert');
        System.assertEquals(0, batch.getBlocked(), 'AK4: 0 blockiert');
    }

    // ------------------------------------------------------------------
    // AK5: nach Löschung sind Nachweise lesbar, alte Werte sind weg
    // ------------------------------------------------------------------

    @isTest
    static void ac5_nachLoeschung_nachweiseLesbarAlteWerteNirgends() {
        Contact c = piiContact('Ak5Nachweis', null);
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31);
        insert c;

        Test.startTest();
        ContactErasureBatch batch = new ContactErasureBatch();
        driveBatch(batch, scopeByIds(new Set<Id>{ c.Id }));
        Test.stopTest();

        Contact stored = [SELECT Loeschanfrage_Status__c, Loeschanfrage_Datum__c,
                                 Loeschung_Ausgefuehrt_Am__c, Loeschanfrage_Prozess__c,
                                 FirstName, Email, Birthdate
                          FROM Contact WHERE Id = :c.Id];
        System.assertEquals(ST_GELOESCHT, stored.Loeschanfrage_Status__c,
            'AK5: Status Geloescht');
        System.assertNotEquals(null, stored.Loeschanfrage_Datum__c,
            'AK5: Eingangsdatum als Nachweis lesbar');
        System.assertNotEquals(null, stored.Loeschung_Ausgefuehrt_Am__c,
            'AK5: Ausführungsdatum gesetzt');
        System.assertEquals('Automatisch', stored.Loeschanfrage_Prozess__c,
            'AK5: ausführender Prozess = Automatisch');
        // Alte Werte sind in KEINEM lesbaren Feld wiederzufinden:
        System.assertEquals(null, stored.FirstName, 'AK5: alter FirstName nicht lesbar');
        System.assertEquals(null, stored.Email, 'AK5: alte Email nicht lesbar');
        System.assertEquals(null, stored.Birthdate, 'AK5: altes Birthdate nicht lesbar');
        // Feldhistorie (P-1/S2): IsFieldHistoryTracked ist ein TOOLING-Feld,
        // nicht über Apex-SOQL abfragbar — der Org-Check läuft als
        // CLI-Messung (FieldDefinition via Tooling, siehe Notizen + Jira-Report).
    }

    // ------------------------------------------------------------------
    // AK6: Rückzug < 30 Tage erfasst (Datum + Person), keine Löschung
    // ------------------------------------------------------------------

    @isTest
    static void ac6_rueckzugVorFrist_erfasstMitDatumUndPersonOhneLoeschung() {
        User w = userMitPS();
        Contact c;
        Test.startTest();
        System.runAs(w) {
            c = new Contact(LastName = 'Ak6Rueckzug', FirstName = 'Erika',
                            Email = 'ak6@example.invalid');
            c.Loeschanfrage_Datum__c = Date.today(); // Fälligkeit in 30 Tagen
            insert c;
            c.Loeschanfrage_Status__c = ST_ZURUECKGEZOGEN;
            update c; // -> Trigger Transition 2
        }
        // Batch als Admin: der Scope-Ausschluss ist hier die Eigenschaft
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
        System.assertEquals('ak6@example.invalid', stored.Email, 'AK6: keine Anonymisierung');
        System.assertEquals(0, batch.getAnonymized(), 'AK6: Batch toucht den Kontakt nicht');
    }

    @isTest
    static void ac6b_rueckzugNachFristEnde_wirdAbgelehnt() {
        Contact c = new Contact(LastName = 'Ak6bZuSpaet');
        c.Loeschanfrage_Datum__c = Date.today().addDays(-31); // Fälligkeit = gestern
        insert c;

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
            'AK6-Wächter: Rückzug nach Fristende muss abgelehnt werden (VR)');
        System.assertEquals(true, String.valueOf(caught.getMessage()).contains('Rückzug'),
            'Ablehnung über die Validierungsregel, nicht über einen sonstigen Fehler');
    }
}