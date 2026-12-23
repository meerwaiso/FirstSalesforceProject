/**
 * [SCRUM-550] AC9 — KontingentNotifyJob: Schwellen, Einmaligkeit,
 * Import-Sperre (Design ADR-6, U2).
 *
 * E-Mails sind in der Test-Org NICHT verifizierbar (EmailMessage 0
 * Zeilen, Deliverability — Haus-Befund 537). Artefakt daher:
 *  - Notify-Markierungsfelder (Notify_Low_Stock__c / Notify_Ablauf__c)
 *    als DB-Zustand nach Batch-Lauf,
 *  - buildMessage() als reiner, SOQL-freier Pure-Test (Haus 428/537).
 *
 * House-Shape (SCRUM550KontingentEngineTest / 537):
 *  - Setup-DML (User + PermissionSetAssignment) strikt VOR dem runAs-Block
 *    (MIXED_DML),
 *  - fachliches DML + Verifikations-SOQL INNERHALB System.runAs,
 *  - Test.startTest/stopTest EIN Paar pro Methode,
 *  - Testdaten deterministisch relativ zu Date.today() (Ablauf-/
 *    Schwelle-Fenster), keine Date.today()-Buchungsdaten.
 *
 * Kandidaten-Query des Jobs (SYSTEM_MODE): Aus_Altdaten_Import__c=false,
 * Rest_Stunden__c > 0, Ablaufdatum__c >= TODAY. Engine-Space-Felder
 * (Rest_Stunden__c) werden per SYSTEM_MODE-Update gesetzt (ADR-1).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
@isTest
private class SCRUM550NotifyTest {

    private static final Date WEIT = Date.valueOf('2027-06-30');

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        String alias = ('k550n' + tag).length() > 8
            ? ('k550n' + tag).substring(0, 8) : ('k550n' + tag);
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Kontingent' + tag,
            Alias = alias,
            Email = 's550n' + tag + '_' + stamp + '@example.invalid',
            Username = 's550n' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true // Objekt-Edit nicht capped (537)
        );
        insert u; // Setup-DML (MIXED_DML: VOR allem fachlichen)
        return u;
    }

    private static void assignAllPS(User u) {
        // 442-Object-Access: Fixture-User inserten Account UNTER runAs
        // (Haus-Prezedenz 547/EngineTest — Standard-User hat in dieser
        // Org keine Account-/Case-Objektzugriffe).
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name IN ('SCRUM550_Agent',
                                                 'SCRUM550_Teamleitung',
                                                 'SCRUM550_Innendienst',
                                                 'SCRUM442_TestObjectAccess')];
        System.assertEquals(4, ps.size(),
            'precondition: alle drei SCRUM550-PS + 442-Object-Access deployed');
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (PermissionSet p : ps) {
            psa.add(new PermissionSetAssignment(
                AssigneeId = u.Id, PermissionSetId = p.Id));
        }
        insert psa; // Setup-DML
    }

    /** Engine-Space-Write (PS: Rest_Stunden__c editable=false — ADR-1). */
    private static void setRest(Id blockId, Decimal rest) {
        Database.update(new List<Stundenblock__c>{
            new Stundenblock__c(Id = blockId, Rest_Stunden__c = rest)
        }, false, AccessLevel.SYSTEM_MODE);
    }

    private static Stundenblock__c blockState(Id blockId) {
        return [SELECT Notify_Low_Stock__c, Notify_Ablauf__c
                FROM Stundenblock__c
                WHERE Id = :blockId WITH SYSTEM_MODE LIMIT 1];
    }

    private static void runBatch() {
        Test.startTest();
        Database.executeBatch(new KontingentNotifyJob(),
                              KontingentNotifyJob.DEFAULT_BATCH_SIZE);
        Test.stopTest();
    }

    // ------------------------------------------------- Schwelle 1 (Defaults)

    /**
     * AC9/U2: Rest <= 20 % der Anfangs-Stunden (Default, kein Config-
     * Record) und Notify_Low_Stock__c = null -> Markierung = Today().
     * Ablaufdatum WEIT -> Notify_Ablauf__c bleibt null (Schwellen
     * entkoppelt).
     */
    @isTest
    static void lowStockDefaultThreshold_marksBlock() {
        User u = mkUser('n1');
        assignAllPS(u);
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Notify Default');
            insert acc; // OwnerId = running user (u) -> Empfaenger-Kette
            Stundenblock__c b = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = WEIT);
            insert b; // Trigger: Rest = Anfangs
            setRest(b.Id, 15); // 15 % <= 20 % Default

            runBatch();

            Stundenblock__c s = blockState(b.Id);
            System.assertEquals(Date.today(), s.Notify_Low_Stock__c,
                'AC9: Low-Stock-Markierung = Today (Default 20 %)');
            System.assertEquals(null, s.Notify_Ablauf__c,
                'Ablauf WEIT -> Ablauf-Schwelle darf nicht feuern');
        }
    }

    /** Rest ueber 20 % (Default) -> KEINE Markierung (falsifizierbar:
     *  derselbe Block mit setRest(15) wuerde feuern — sieh o. Methode). */
    @isTest
    static void aboveThreshold_noMark() {
        User u = mkUser('n2');
        assignAllPS(u);
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Notify Oben');
            insert acc;
            Stundenblock__c b = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = WEIT);
            insert b;
            setRest(b.Id, 21); // 21 % > 20 % Default

            runBatch();

            System.assertEquals(null, blockState(b.Id).Notify_Low_Stock__c,
                '21 % > 20 % Default -> keine Low-Stock-Markierung');
        }
    }

    // ------------------------------------------------- Schwelle 2 (Defaults)

    /** Ablauf in 10 Tagen (<= 30 Default), Rest > 0 -> Notify_Ablauf__c
     *  = Today(); Low-Stock bleibt null (Rest 50 von 100 = 50 %). */
    @isTest
    static void expiryDefaultWindow_marksBlock() {
        User u = mkUser('n3');
        assignAllPS(u);
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Notify Ablauf');
            insert acc;
            Stundenblock__c b = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = Date.today().addDays(10));
            insert b;
            setRest(b.Id, 50);

            runBatch();

            Stundenblock__c s = blockState(b.Id);
            System.assertEquals(Date.today(), s.Notify_Ablauf__c,
                'AC9: Ablauf-Markierung = Today (Default 30 Tage)');
            System.assertEquals(null, s.Notify_Low_Stock__c,
                'Rest 50 % > 20 % -> Low-Stock-Schwelle darf nicht feuern');
        }
    }

    // ------------------------------------------------- Config ueberschreibt

    /**
     * Config-Record (Fast_Leer_Prozent__c=50, Ablauf_Warn_Tage__c=5):
     *  - Block A: 35 % von 100 -> UNTER Config-50 %, UEBER Default-20 %
     *    -> markiert NUR wenn die Config gelesen wird.
     *  - Block B: Ablauf in 10 Tagen -> UNTER Default-30, UEBER
     *    Config-5 -> NICHT markiert, wenn Config wirkt.
     * Beide Assertions zusammen falsifizieren: ohne Config-Lesart
     * wuerde A null und B Today sein — genau umgekehrt.
     */
    @isTest
    static void configThresholds_overrideDefaults() {
        User u = mkUser('n4');
        assignAllPS(u);
        System.runAs(u) {
            insert new Kontingent_Config__c(
                Fast_Leer_Prozent__c = 50,
                Ablauf_Warn_Tage__c = 5);

            Account acc = new Account(Name = 'K550 Notify Config');
            insert acc;
            Stundenblock__c a = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = WEIT);
            insert a;
            setRest(a.Id, 35); // 35 %: > Default 20, <= Config 50

            Stundenblock__c b = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = Date.today().addDays(10));
            insert b;
            setRest(b.Id, 80); // 80 % -> keine Low-Stock; nur Ablauf zaehlt

            runBatch();

            System.assertEquals(Date.today(), blockState(a.Id).Notify_Low_Stock__c,
                'Config 50 %: 35 % muss markiert sein (Default 20 wuerde passen)');
            System.assertEquals(null, blockState(b.Id).Notify_Ablauf__c,
                'Config 5 Tage: Ablauf in 10 Tagen darf NICHT markiert sein');
        }
    }

    // ------------------------------------------------- Einmaligkeit (U2)

    /**
     * U2: max. eine Benachrichtigung je Block + Schwelle. Markierungen
     * sind VORAB auf gestern gesetzt (Block wuerde sonst feuern) ->
     * Batch darf sie NICHT ueberschreiben (bleibt gestern, nicht Today).
     */
    @isTest
    static void alreadyMarked_notReMarked() {
        User u = mkUser('n5');
        assignAllPS(u);
        Date gestern = Date.today().addDays(-1);
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Notify Einmalig');
            insert acc;
            Stundenblock__c b = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = Date.today().addDays(3));
            insert b;
            setRest(b.Id, 10); // beide Schwellen wuerden fulen
            // Markierungen vorab gesetzt (Simulation: gestern notifyt):
            Database.update(new List<Stundenblock__c>{
                new Stundenblock__c(Id = b.Id,
                                    Notify_Low_Stock__c = gestern,
                                    Notify_Ablauf__c = gestern)
            }, false, AccessLevel.SYSTEM_MODE);

            runBatch();

            Stundenblock__c s = blockState(b.Id);
            System.assertEquals(gestern, s.Notify_Low_Stock__c,
                'U2: Low-Stock-Markierung darf nicht ueberschrieben werden');
            System.assertEquals(gestern, s.Notify_Ablauf__c,
                'U2: Ablauf-Markierung darf nicht ueberschrieben werden');
        }
    }

    // ------------------------------------------------- Ausschlusskriterien

    /** AC11/U3: Migrationsblock (Aus_Altdaten_Import__c=true) wird
     *  NIE benachrichtigt — beide Schwellen wuerden sonst fulen. */
    @isTest
    static void importedBlock_neverNotified() {
        User u = mkUser('n6');
        assignAllPS(u);
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Notify Import');
            insert acc;
            Stundenblock__c b = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = Date.today().addDays(1),
                Aus_Altdaten_Import__c = true);
            insert b;
            setRest(b.Id, 1); // 1 % + Ablauf morgen: doppelte Fuellung

            runBatch();

            Stundenblock__c s = blockState(b.Id);
            System.assertEquals(null, s.Notify_Low_Stock__c,
                'AC11: Import-Block nie benachrichtigt (Low-Stock)');
            System.assertEquals(null, s.Notify_Ablauf__c,
                'AC11: Import-Block nie benachrichtigt (Ablauf)');
        }
    }

    /** Abgelaufene Blöcke (Ablaufdatum < TODAY) sind keine Kandidaten,
     *  auch wenn Rest > 0 und Schwelle wuerde fuellen. */
    @isTest
    static void expiredBlock_notACandidate() {
        User u = mkUser('n7');
        assignAllPS(u);
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Notify Abgelaufen');
            insert acc;
            Stundenblock__c b = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = Date.today().addDays(-1));
            insert b;
            setRest(b.Id, 1);

            runBatch();

            Stundenblock__c s = blockState(b.Id);
            System.assertEquals(null, s.Notify_Low_Stock__c,
                'abgelaufen -> keine Markierung');
            System.assertEquals(null, s.Notify_Ablauf__c,
                'abgelaufen -> keine Markierung');
        }
    }

    /** Rest = 0 -> keine Kandidaten (Query: Rest_Stunden__c > 0). */
    @isTest
    static void zeroRest_notACandidate() {
        User u = mkUser('n8');
        assignAllPS(u);
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Notify Leer');
            insert acc;
            Stundenblock__c b = new Stundenblock__c(
                Account__c = acc.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = Date.today().addDays(1));
            insert b;
            setRest(b.Id, 0);

            runBatch();

            System.assertEquals(null, blockState(b.Id).Notify_Low_Stock__c,
                'Rest 0 -> keine Markierung');
            System.assertEquals(null, blockState(b.Id).Notify_Ablauf__c,
                'Rest 0 -> keine Markierung');
        }
    }

    // ------------------------------------------------- buildMessage (pure)

    /** buildMessage ist SOQL-frei und rein (Haus 428/537): gueltige
     *  Adresse -> Message mit Haus-Subject-Format; null/leer -> null. */
    @isTest
    static void buildMessage_pure() {
        Messaging.SingleEmailMessage m =
            KontingentNotifyJob.buildMessage(
                'owner@example.com', 'Vorname Nachname',
                'Kunde AG', 'Ihr Stundenkontingent ist fast leer',
                'Body-Text');
        System.assertNotEquals(null, m, 'gueltige Adresse -> Message');
        System.assertEquals(
            '[Servicestunden] Kunde AG: Ihr Stundenkontingent ist fast leer',
            m.getSubject(), 'Subject-Format Haus-Konvention');
        List<String> tos = m.getToAddresses();
        System.assertEquals(new List<String>{ 'owner@example.com' }, tos,
            'Empfaenger = angegebene Adresse');
        System.assert(m.getPlainTextBody().contains('Body-Text'),
            'Body-Text enthalten');

        System.assertEquals(null,
            KontingentNotifyJob.buildMessage(null, 'N', 'A', 'S', 'B'),
            'null-Adresse -> null (Markierung bleibt trotzdem gesetzt)');
        System.assertEquals(null,
            KontingentNotifyJob.buildMessage('   ', 'N', 'A', 'S', 'B'),
            'Leer-Adresse -> null');
    }

    /** Scheduler hat keine eigene Logik (nur Batch-Start) — Haus-Muster
     *  execute(null) direkt aufrufen (ContactErasureBatchTest:675,
     *  GroupRollupServiceTest:945). Deckt KontingentNotifyScheduler ab. */
    @isTest
    static void scheduler_startetBatchOhneFehler() {
        new KontingentNotifyScheduler().execute(null);
    }
}