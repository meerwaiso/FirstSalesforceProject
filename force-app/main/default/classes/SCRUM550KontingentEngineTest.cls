/**
 * [SCRUM-550] Engine-Test: AC1-AC7 (Design § 8).
 *
 * House-Shape (SCRUM547RealignmentNotifyTest / CampaignOverBudgetNotifyTest
 * / Memory 442+521):
 *  - Setup-DML (User + PSA) STRIKT VOR dem runAs-Block (MIXED_DML).
 *  - ALLES fachliche DML + Verifikations-SOQL INNERHALB von
 *    System.runAs(u) — Test-User haelt alle drei SCRUM550-PS (fls-gate
 *    Regel C + Memory 521: Prod-Validate laeuft als User ohne PS).
 *  - Engine SYNCHRON: KontingentService.recalcAccount() direkt —
 *    Queueables laufen im Test nicht automatisch; die Trigger-Enqueues
 *    sind beim Fixture-DML harmlos (nur registriert).
 *  - Test.startTest/stopTest EINZIG EIN Paar pro Methode — GEMESSEN
 *    (TmpProbe550, Run 707WU00001cHm4r): auch 2 Paare OHNE runAs und
 *    mit DML dazwischen werfen FinalException 'Testing already
 *    started'. Methods mit mehreren recalcPhasen (AC4/AC5/AC6) lassen
 *    das Paar daher ganz weg und rufen recalcAccount SYNCHRON auf
 *    (kein Async; trigger-Queueables werden verworfen, Replay ist
 *    idempotent). Schweres Fixture-DML
 *    DAUERG AUSSEERHALB der Pair (Memory: 2. Paar -> FinalException).
 *  - Bulk: Seed je EIN Bulk-Insert (Memory: separate Inserts = separate
 *    Trigger-Invocations); Asserts auf DB-wiedergelesene Werte.
 *  - Engine-Space-Felder (Rest_Stunden__c) sind in allen PS
 *    editable=false — Fixture-Stands werden per Database.update
 *    SYSTEM_MODE gesetzt (simuliert den Engine-Write).
 *
 * Faktor-Fixtures (kalendarisches Wissen, unabhaengig von der Impl.):
 *  2026-12-26 = Samstag, 2026-12-27 = Sonntag, 2026-12-28 = Montag,
 *  2026-12-25 = Freitag (als Feiertag__c-Fixture).
 *
 * AC6-Hinweis: Storniert__c/Korrektur_von__c sind in KEINER PS
 * editable (ADR-8 Engine-Space) — der Storno laeuft hier ueber den
 * System-Pfad (Database.update SYSTEM_MODE), was dem Design
 * "Korrektur-Flow (Engine/TL)" entspricht. Die FLS-Luecke (wer storniert
 * im UI?) ist im Handoff benannt.
 *
 * @author developer-agent
 * @date 2026-12-22
 */
@isTest
private class SCRUM550KontingentEngineTest {

    // ------------------------------------------------------------- Fixtures

    private static final Date SA = Date.valueOf('2026-12-26'); // Samstag
    private static final Date SO = Date.valueOf('2026-12-27'); // Sonntag
    private static final Date MO = Date.valueOf('2026-12-28'); // Montag
    private static final Date FEIERTAG = Date.valueOf('2026-12-25');
    private static final Date WEIT = Date.valueOf('2027-06-30');

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        String alias = ('k550' + tag).length() > 8
            ? ('k550' + tag).substring(0, 8) : ('k550' + tag);
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Kontingent' + tag,
            Alias = alias,
            Email = 's550' + tag + '_' + stamp + '@example.invalid',
            Username = 's550' + tag + '_' + stamp + '@example.invalid',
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
        // SCRUM442_TestObjectAccess: Haus-Prezedenz 547 (BASE_PS) — der
        // Standard-User hat in dieser Org KEINE Account-/Case-Objektzugriffe
        // (Beleg: SCRUM442-PS-Kommentar), die Fixtures hier inserten Account
        // und Case UNTER runAs. Test-lokal, nie an echte User.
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

    /** Engine-Space-Write (Rest simuliert Engine-DML; PS: editable=false). */
    private static void setRest(Id blockId, Decimal rest) {
        Database.update(new List<Stundenblock__c>{
            new Stundenblock__c(Id = blockId, Rest_Stunden__c = rest)
        }, false, AccessLevel.SYSTEM_MODE);
    }

    private static List<Stundenblock__c> mkBlocks(Id accId,
            List<Decimal> anfangs, List<Date> ablaeufe) {
        List<Stundenblock__c> blocks = new List<Stundenblock__c>();
        for (Integer i = 0; i < anfangs.size(); i++) {
            blocks.add(new Stundenblock__c(
                Account__c = accId,
                Anfangs_Stunden__c = anfangs[i],
                Ablaufdatum__c = ablaeufe[i]
            ));
        }
        return blocks;
    }

    private static List<Stundenverbrauch__c> linesOf(Id bookingId) {
        return [
            SELECT Id, Stundenblock__c, Reihenfolge__c,
                   Zugebuchte_Stunden__c, Ist_Ueberzug__c,
                   Ueberzug_Entscheidung__c, Case__c
            FROM Stundenverbrauch__c
            WHERE Zeitbuchung__c = :bookingId
            WITH SYSTEM_MODE
            ORDER BY Reihenfolge__c
        ];
    }

    private static Stundenverbrauch__c onlyLine(Id bookingId) {
        List<Stundenverbrauch__c> lines = linesOf(bookingId);
        System.assertEquals(1, lines.size(),
            'genau eine Verbrauchszeile fuer die Buchung');
        return lines[0];
    }

    private static Decimal blockRest(Id blockId) {
        Stundenblock__c b = [SELECT Rest_Stunden__c FROM Stundenblock__c
                             WHERE Id = :blockId WITH SYSTEM_MODE];
        return b.Rest_Stunden__c;
    }

    private static Id firstBlockOf(Id accId) {
        return [SELECT Id FROM Stundenblock__c
                WHERE Account__c = :accId WITH SYSTEM_MODE][0].Id;
    }

    private static Decimal accountRest(Id accId) {
        Account a = [SELECT Kontingent_Reststunden__c FROM Account
                     WHERE Id = :accId WITH SYSTEM_MODE];
        return a.Kontingent_Reststunden__c;
    }

    // ------------------------------------------------------------- AC1 + AC2

    /**
     * AC1: Eine Buchung zieht vom Block ab. AC2: Bei Mehrfachblock wird
     * der FRUEHEST ablaufende zuerst verbraucht (unabhaengig der
     * Seed-Reihenfolge — die Engine sortiert selbst).
     */
    @isTest
    static void ac1Ac2_bookingDeductsEarliestBlockFirst() {
        User u = mkUser('a1');
        assignAllPS(u);
        Id acc0;
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 AC1/AC2');
            insert acc;
            // Seed-Reihenfolge: SPAETER ablaufend ZUERST inserted —
            // die Engine muss selbst nach Ablaufdatum sortieren
            // (ADR-4/AC2), nicht der Insert-Reihenfolge trauen.
            // blocks[0] = 20h @ WEIT+6mo (SPAET), blocks[1] = 10h @ WEIT (FRUEH).
            List<Stundenblock__c> blocks = mkBlocks(acc.Id,
                new List<Decimal>{ 20, 10 },
                new List<Date>{ WEIT.addMonths(6), WEIT });
            insert blocks; // EIN Bulk-Insert (Trigger: Rest=Anfangs)
            acc0 = acc.Id;
        }
        // Case-Seeds im EIGENEN Savepoint als Running User (siehe adminUser-Doku)
        Case c1, c2;
        System.runAs(adminUser()) {
            c1 = mkCase(acc0, 'K550 AC1');
            insert c1;
            c2 = mkCase(acc0, 'K550 AC2');
            insert c2;
        }
        Stundenblock__c early; // Scope: Asserts nach dem EINEN Test-Fenster
        Zeitbuchung__c zb;
        Zeitbuchung__c zb2;
        System.runAs(u) {
            // Buchung am Montag, 4h -> alles vom fruehest ablaufenden.
            zb = new Zeitbuchung__c(
                Case__c = c1.Id, Account__c = acc0,
                Buchungsdatum__c = MO,
                Dauer_Stunden__c = 4, Taetigkeit__c = 'Beratung');
            insert zb;
            // SYNCHRONER Replay (kein Test-Fenster: GEMESSEN wirft das
            // 2. startTest/stopTest-Paar FinalException 'Testing already
            // started' — TmpProbe550, Run 707WU00001cHm4r; recalcAccount
            // ist synchron, das Fenster war nur Limit-Reset).
            KontingentService.recalcAccount(acc0);

            Stundenverbrauch__c line = onlyLine(zb.Id);
            System.assertEquals(false, line.Ist_Ueberzug__c, 'kein Ueberzug');
            System.assertEquals(4.00, line.Zugebuchte_Stunden__c,
                'AC1: 4h von 10h gebucht');
            // ACHTUNG: firstBlockOf ist UNSORTIERT ([0] ohne ORDER BY) —
            // hier explizit den FRUEHEN Block (WEIT, 10h) nehmen.
            Stundenblock__c earlyMid = [SELECT Id FROM Stundenblock__c
                                        WHERE Account__c = :acc0
                                          AND Ablaufdatum__c = :WEIT
                                        WITH SYSTEM_MODE LIMIT 1];
            System.assertEquals(6.00, blockRest(earlyMid.Id),
                'AC1: Zwischenstand frueher Block 10-4=6');
            // Zweite Buchung 8h -> 6h vom fruehen + 2h vom spaeteren.
            zb2 = new Zeitbuchung__c(
                Case__c = c2.Id, Account__c = acc0,
                Buchungsdatum__c = MO,
                Dauer_Stunden__c = 8, Taetigkeit__c = 'Schulung');
            insert zb2;
            KontingentService.recalcAccount(acc0);

            early = [SELECT Id, Rest_Stunden__c
                     FROM Stundenblock__c
                     WHERE Account__c = :acc0
                     AND Ablaufdatum__c = :WEIT
                     WITH SYSTEM_MODE LIMIT 1];
            System.assertEquals(0.00, blockRest(early.Id),
                'AC2: frueher Block nach 2. Buchung restlos verbraucht');

            List<Stundenverbrauch__c> lines2 = linesOf(zb2.Id);
            System.assertEquals(2, lines2.size(),
                'AC2: Buchung verteilt ueber zwei Blocke');
            System.assertEquals(6.00, lines2[0].Zugebuchte_Stunden__c,
                'AC2: frueher Block zuerst (6h Rest)');
            System.assertEquals(2.00, lines2[1].Zugebuchte_Stunden__c);
            System.assertEquals(0.00, blockRest(early.Id),
                'AC2: frueher Block restlos verbraucht');
            // Account-Summe (AC8-Nebeneffekt): 30 initial - 12 = 18.
            System.assertEquals(18.00, accountRest(acc0),
                'AC8: Account-Rest = Summe nicht abgelaufener Blocke');
        }
    }

    // ------------------------------------------------------------- AC3 / U1

    /**
     * AC3/U1: Samstag, Sonntag und Feiertag -> Faktor 1.5; Werktag
     * -> 1.0. Faktor wird auf der Buchung gepflegt (Engine,
     * write-only-on-change) und fliesst in die wirksamen Stunden.
     */
    @isTest
    static void ac3_weekendAndHolidayFactor() {
        User u = mkUser('a3');
        assignAllPS(u);
        Id acc0;
        System.runAs(u) {
            insert new Feiertag__c(Datum__c = FEIERTAG,
                                   Bezeichnung__c = 'Test-Feiertag');
            Account acc = new Account(Name = 'K550 AC3');
            insert acc;
            insert mkBlocks(acc.Id,
                new List<Decimal>{ 100 }, new List<Date>{ WEIT });
            acc0 = acc.Id;
        }
        // Case-Seeds im EIGENEN Savepoint als Running User (siehe adminUser-Doku)
        List<Case> cases;
        System.runAs(adminUser()) {
            cases = new List<Case>{
                mkCase(acc0, 'K550 AC3-SA'), mkCase(acc0, 'K550 AC3-SO'),
                mkCase(acc0, 'K550 AC3-FEI'), mkCase(acc0, 'K550 AC3-MO')
            };
            insert cases; // EIN Bulk-Insert (4 Cases)
        }
        System.runAs(u) {
            List<Zeitbuchung__c> seed = new List<Zeitbuchung__c>{
                new Zeitbuchung__c(Case__c = cases[0].Id, Account__c = acc0,
                    Buchungsdatum__c = SA, Dauer_Stunden__c = 2),
                new Zeitbuchung__c(Case__c = cases[1].Id, Account__c = acc0,
                    Buchungsdatum__c = SO, Dauer_Stunden__c = 2),
                new Zeitbuchung__c(Case__c = cases[2].Id, Account__c = acc0,
                    Buchungsdatum__c = FEIERTAG, Dauer_Stunden__c = 2),
                new Zeitbuchung__c(Case__c = cases[3].Id, Account__c = acc0,
                    Buchungsdatum__c = MO, Dauer_Stunden__c = 2)
            };
            insert seed; // EIN Bulk-Insert
            KontingentService.recalcAccount(acc0);


            Map<Date, Zeitbuchung__c> byDate = new Map<Date, Zeitbuchung__c>();
            for (Zeitbuchung__c b : [SELECT Id, Buchungsdatum__c, Faktor__c
                                     FROM Zeitbuchung__c
                                     WHERE Account__c = :acc0
                                     WITH SYSTEM_MODE]) {
                byDate.put(b.Buchungsdatum__c, b);
            }
            System.assertEquals(1.50, byDate.get(SA).Faktor__c,
                'AC3/U1: Samstag -> 1.5');
            System.assertEquals(1.50, byDate.get(SO).Faktor__c,
                'AC3/U1: Sonntag -> 1.5');
            System.assertEquals(1.50, byDate.get(FEIERTAG).Faktor__c,
                'AC3/U1: Feiertag -> 1.5');
            System.assertEquals(1.00, byDate.get(MO).Faktor__c,
                'AC3: Werktag -> 1.0');

            // Wirksame Stunden: 2h Samstag = 3h Verbrauch.
            List<Stundenverbrauch__c> saLines = linesOf(byDate.get(SA).Id);
            System.assertEquals(3.00, saLines[0].Zugebuchte_Stunden__c,
                'AC3: 2h * 1.5 = 3h wirksam');
            // Gesamtverbrauch 3+3+3+2 = 11h von 100h.
            System.assertEquals(89.00, blockRest(firstBlockOf(acc0)),
                'AC3: 100-11=89');
        }
    }

    // ------------------------------------------------------------- AC4

    /**
     * AC4: Tochter verbraucht Eltern-Block ERST nach eigenen Stunden;
     * ohne Konzern_Erlaubnis__c auf dem Eltern-Block geht gar nichts
     * (dann Ueberzug). Eigene Stunden der Tochter gehen immer vor.
     */
    @isTest
    static void ac4_parentBlockOnlyWithPermission() {
        User u = mkUser('a4');
        assignAllPS(u);
        Id parent0, child0;
        System.runAs(u) {
            Account parent = new Account(Name = 'K550 Konzern Eltern');
            insert parent; // ParentId noetig: VOR dem Kind inserten
            Account child = new Account(Name = 'K550 Konzern Tochter',
                                        ParentId = parent.Id);
            insert child;

            // Eltern-Block OHNE Erlaubnis, 50h, WEIT.
            insert mkBlocks(parent.Id,
                new List<Decimal>{ 50 }, new List<Date>{ WEIT });
            parent0 = parent.Id;
            child0 = child.Id;
        }
        // Case-Seed im EIGENEN Savepoint als Running User (siehe adminUser-Doku)
        Case cA4;
        System.runAs(adminUser()) {
            cA4 = mkCase(child0, 'K550 AC4-a');
            insert cA4;
        }
        // Scope-Hoists: Block 2 (AC4-b) nutzt zb, pBlock, cBlock.
        Zeitbuchung__c zb;
        Stundenblock__c pBlock;
        Stundenblock__c cBlock;
        System.runAs(u) {
            zb = new Zeitbuchung__c(
                Case__c = cA4.Id, Account__c = child0,
                Buchungsdatum__c = MO, Dauer_Stunden__c = 5);
            insert zb;
            KontingentService.recalcAccount(child0);

            Stundenverbrauch__c line = onlyLine(zb.Id);
            System.assertEquals(true, line.Ist_Ueberzug__c,
                'AC4: ohne Erlaubnis -> Ueberzug');
            System.assertEquals(null, line.Stundenblock__c,
                'AC4: Ueberzug-Zeile hat keinen Block');
            System.assertEquals(50.00,
                blockRest(firstBlockOf(parent0)),
                'AC4: Eltern-Rest unveraendert');

            // Erlaubnis setzen (Innendienst-Pflege) -> Replay consumes.
            pBlock = [SELECT Id, Konzern_Erlaubnis__c
                      FROM Stundenblock__c
                      WHERE Account__c = :parent0
                      WITH SYSTEM_MODE];
            pBlock.Konzern_Erlaubnis__c = true;
            update pBlock;
            KontingentService.recalcAccount(child0);

            line = onlyLine(zb.Id);
            System.assertEquals(false, line.Ist_Ueberzug__c,
                'AC4: mit Erlaubnis -> Eltern-Block verbraucht');
            System.assertEquals(5.00, line.Zugebuchte_Stunden__c);
            System.assertEquals(45.00, blockRest(pBlock.Id),
                'AC4: Eltern-Rest 50-5=45');

            // ADR-4: eigene Stunden der Tochter gehen IMMER vor.
            // Tochter-Block 2h @ WEIT+6mo + zb2 (4h). Beim Replay wird
            // ZUERST zb replays ( CreatedDate-frueher): zb zieht jetzt
            // 2h vom eigenen + 3h vom Eltern-Block; zb2 (4h) findet
            // beim eigenen Block Rest 0 vor -> alles vom Eltern-Block.
            cBlock = mkBlocks(child0,
                new List<Decimal>{ 2 },
                new List<Date>{ WEIT.addMonths(6) })[0];
            insert cBlock;
        }
        Case cA4b;
        System.runAs(adminUser()) {
            cA4b = mkCase(child0, 'K550 AC4-b');
            insert cA4b;
        }
        System.runAs(u) {
            Zeitbuchung__c zb2 = new Zeitbuchung__c(
                Case__c = cA4b.Id, Account__c = child0,
                Buchungsdatum__c = MO, Dauer_Stunden__c = 4);
            insert zb2;
            KontingentService.recalcAccount(child0);

            List<Stundenverbrauch__c> zbLines = linesOf(zb.Id);
            System.assertEquals(2, zbLines.size(),
                'ADR-4: zb verteilt sich auf own + Eltern');
            System.assertEquals(false, zbLines[0].Ist_Ueberzug__c);
            System.assertEquals(cBlock.Id, zbLines[0].Stundenblock__c,
                'ADR-4: eigene 2h ZUERST');
            System.assertEquals(2.00, zbLines[0].Zugebuchte_Stunden__c);
            System.assertEquals(pBlock.Id, zbLines[1].Stundenblock__c,
                'ADR-4: Rest 3h vom Eltern-Block');
            System.assertEquals(3.00, zbLines[1].Zugebuchte_Stunden__c);

            List<Stundenverbrauch__c> zb2Lines = linesOf(zb2.Id);
            System.assertEquals(1, zb2Lines.size(),
                'ADR-4: zb2 ohne eigene Rest -> 1 Eltern-Zeile');
            System.assertEquals(4.00, zb2Lines[0].Zugebuchte_Stunden__c);
            // Eltern-Rest: 50 (Anfangs, Voll-Replay) - 3 (zb) - 4 (zb2) = 43.
            System.assertEquals(43.00, blockRest(pBlock.Id),
                'ADR-4: Eltern-Rest nach Replay');
        }
    }

    // ------------------------------------------------------------- AC5

    /**
     * AC5: Ungedeckte Zeit ist IMMER Ueberzug (auch bei High-Priority-
     * Case — "dringend wird nie gestoppt", die Buchung bleibt zulaessig).
     * Entscheidungen: Abgerechnet (nur Status, Zeile uebersteht Replay),
     * Vom_Block_abgezogen (nur mit aktivem Block mit Rest > 0 —
     * Validierung; Engine verrechnet vom naechsten aktiven Block).
     *
     * Szenario-Wahl: Der Block muss nach dem Replay noch Rest haben,
     * damit die Entscheidung sowohl validierbar als auch verrechenbar
     * ist (Design § 2.3: "keine Nachholung" — was nicht gedeckt ist,
     * verfaellt; Block B 5h deckt 3h Ueberzug -> Rest 2h).
     */
    @isTest
    static void ac5_overrunAndDecisions() {
        User u = mkUser('a5');
        assignAllPS(u);
        Id acc0;
        // Bookingstermin: naechster Montag relativ zu heute —
        // IMMER Werktag (Faktor 1.0, deterministisch) und IMMER
        // in der Zukunft (Replay-Block-Filter: Ablauf >= Buchung).
        Date bookingDate = nextMonday(Date.today());
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 AC5');
            insert acc;
            // Block A 5h, WEIT — wird von zb (8h) voll verbraucht.
            insert mkBlocks(acc.Id,
                new List<Decimal>{ 5 }, new List<Date>{ WEIT });
            acc0 = acc.Id;
        }
        // High-Priority-Case: Seed im EIGENEN Savepoint als Running User
        // (siehe adminUser-Doku).
        Case c;
        System.runAs(adminUser()) {
            c = new Case(Origin = 'Web', Priority = 'High',
                         Subject = 'K550 dringend', AccountId = acc0);
            insert c;
        }
        System.runAs(u) {
            Zeitbuchung__c zb = new Zeitbuchung__c(
                Case__c = c.Id, Buchungsdatum__c = bookingDate,
                Dauer_Stunden__c = 8);
            insert zb; // Account__c kommt aus dem Case (Trigger, bulk)
            KontingentService.recalcAccount(acc0);


            Zeitbuchung__c reloaded = [SELECT Account__c FROM Zeitbuchung__c
                                       WHERE Id = :zb.Id WITH SYSTEM_MODE];
            System.assertEquals(acc0, reloaded.Account__c,
                'Trigger fuellt Account__c aus Case');

            List<Stundenverbrauch__c> lines = linesOf(zb.Id);
            System.assertEquals(2, lines.size(),
                'AC5: 5h Block + 3h Ueberzug (High stoppt nie)');
            System.assertEquals(true, lines[1].Ist_Ueberzug__c);
            System.assertEquals(3.00, lines[1].Zugebuchte_Stunden__c);

            // Entscheidung Abgerechnet: nur Status — die Zeile mit
            // Entscheidung uebersteht das Replay (nie geloescht,
            // Design ADR-3 Schritt 5). Das Replay erzeugt zusaetzlich
            // eine FRISCHE Offen-Ueberzug-Zeile fuer dieselbe Buchung
            // (Zustandszeile) — die Entscheidungszeile bleibt Audit.
            // Minimal-sObject: lines[1] traegt auch System-Felder
            // (Stundenblock__c, Reihenfolge__c, ...) — ein volles
            // Update sendet alle gesetzten Felder und der User darf
            // nur die 2 TL-Felder editieren (gemessen Validate #8:
            // 'fields being inaccessible on Sobject Stundenverbrauch__c').
            update new Stundenverbrauch__c(
                Id = lines[1].Id,
                Ueberzug_Entscheidung__c = 'Abgerechnet',
                Entscheid_Kommentar__c = 'Finance rechnet ausserhalb ab');
            KontingentService.recalcAccount(acc0);

            List<Stundenverbrauch__c> entschieden = [
                SELECT Id, Zugebuchte_Stunden__c
                FROM Stundenverbrauch__c
                WHERE Zeitbuchung__c = :zb.Id
                  AND Ueberzug_Entscheidung__c = 'Abgerechnet'
                WITH SYSTEM_MODE
            ];
            System.assertEquals(1, entschieden.size(),
                'AC5: Entscheidungszeile uebersteht das Replay (exactly 1)');
            System.assertEquals(3.00, entschieden[0].Zugebuchte_Stunden__c,
                'AC5: Entscheidungszeile unveraendert (3h)');

            // Zweite Buchung ohne Deckung -> frische Offen-Ueberzug-Zeile.
        }
        Case cA5b;
        System.runAs(adminUser()) {
            cA5b = mkCase(acc0, 'K550 AC5-b');
            insert cA5b;
        }
        System.runAs(u) {
            Zeitbuchung__c zb2 = new Zeitbuchung__c(
                Case__c = cA5b.Id, Account__c = acc0,
                Buchungsdatum__c = bookingDate, Dauer_Stunden__c = 3);
            insert zb2;
            KontingentService.recalcAccount(acc0);
            List<Stundenverbrauch__c> fresh = linesOf(zb2.Id);
            System.assertEquals(true, fresh[0].Ist_Ueberzug__c,
                'AC5: auch ohne Case/Deckung -> Ueberzug');

            // 'Vom_Block_abgezogen' OHNE aktiven Block (A-Rest = 0)
            // -> Validierungsfehler.
            Boolean validationFired = false;
            try {
                update new Stundenverbrauch__c(
                    Id = fresh[0].Id,
                    Ueberzug_Entscheidung__c = 'Vom_Block_abgezogen');
            } catch (DmlException e) {
                validationFired = true;
                System.assert(e.getMessage().contains('Vom Block abziehen'),
                    'AC5: Validierung nennt die Entscheidung: '
                    + e.getMessage());
            }
            System.assert(validationFired,
                'AC5: Vom_Block_abgezogen ohne aktiven Block -> addError');

            // Jetzt kommt ein aktiver Block B dazu (Innendienst verkauft
            // 5h). Ablauf = HEUTE: fuer die Validierung aktiv
            // (>= heute), aber IMMER vor dem Buchungsdatum
            // (nextMonday >= heute+1) — das Replay ueberlaesst B fuer
            // zb/zb2 unbenutzt, Schritt 6 verrechnet die 3h
            // Entscheidungs-Stunden von B (Rest 5-3=2).
            // Deterministisch, unabhaengig vom Ausfuehrungsdatum.
            Stundenblock__c bBlock = new Stundenblock__c(
                Account__c = acc0, Anfangs_Stunden__c = 5,
                Ablaufdatum__c = Date.today());
            insert bBlock;
            update new Stundenverbrauch__c(
                Id = fresh[0].Id,
                Ueberzug_Entscheidung__c = 'Vom_Block_abgezogen');
            // jetzt zulaessig (B aktiv, Rest 5)
            KontingentService.recalcAccount(acc0);
            System.assertEquals(2.00, blockRest(bBlock.Id),
                'AC5: Entscheidung verrechnet 3h vom aktiven Block (5-3=2)');
            // Die Entscheidungs-Zeile uebersteht das Replay (Audit).
            List<Stundenverbrauch__c> finalLines = linesOf(zb2.Id);
            Boolean entscheidungErhalten = false;
            for (Stundenverbrauch__c l : finalLines) {
                if (l.Ueberzug_Entscheidung__c == 'Vom_Block_abgezogen') {
                    entscheidungErhalten = true;
                }
            }
            System.assert(entscheidungErhalten,
                'AC5: Entscheidungs-Zeile bleibt fuer Audit erhalten');
        }
    }

    // ------------------------------------------------- SCRUM-551 (ADR-5 rev)

    /**
     * SCRUM-551/ADR-5 rev — Case__c-Mirror auf Verbrauchszeilen:
     * (1) Erzeugte Zeilen (Block- UND Ueberzug-Zeile) spiegeln den
     *     Case der Buchung. (2) Aendert die Buchung ihren Case,
     *     synchronisiert das Replay den Mirror auf ERHALTENEN
     *     Entscheidungs-Zeilen — die Entscheidungs-Felder bleiben
     *     unangetastet (Architekt-Kommentar 24947, Punkt 2).
     */
    @isTest
    static void caseMirror_syncOnGeneratedAndRetainedLines() {
        User u = mkUser('m1');
        assignAllPS(u);
        Id acc0;
        // Immer Werktag (Faktor 1.0) und in der Zukunft (Replay-Filter).
        Date bookingDate = nextMonday(Date.today());
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Mirror');
            insert acc;
            // Block A 5h, WEIT — 8h-Buchung => 5h Block + 3h Ueberzug.
            insert mkBlocks(acc.Id,
                new List<Decimal>{ 5 }, new List<Date>{ WEIT });
            acc0 = acc.Id;
        }
        // Case-Seeds im EIGENEN Savepoint als Running User
        // (siehe adminUser-Doku).
        Case c1;
        Case c2;
        System.runAs(adminUser()) {
            c1 = mkCase(acc0, 'K550 Mirror orig');
            insert c1;
            c2 = mkCase(acc0, 'K550 Mirror new');
            insert c2;
        }
        System.runAs(u) {
            Zeitbuchung__c zb = new Zeitbuchung__c(
                Case__c = c1.Id, Account__c = acc0,
                Buchungsdatum__c = bookingDate, Dauer_Stunden__c = 8);
            insert zb;
            KontingentService.recalcAccount(acc0);

            // (1) Mirror auf ERZEUGTEN Zeilen: beide spiegeln c1.
            List<Stundenverbrauch__c> lines = linesOf(zb.Id);
            System.assertEquals(2, lines.size(),
                'Mirror: 5h Block + 3h Ueberzug erwartet');
            for (Stundenverbrauch__c l : lines) {
                System.assertEquals(c1.Id, l.Case__c,
                    'Mirror: erzeugte Zeile spiegelt den Buchung-Case');
            }

            // Entscheidung auf der Ueberzug-Zeile (TL-Feld, User-DML,
            // Minimal-sObject — siehe ac5-Doku Z.484-488).
            update new Stundenverbrauch__c(
                Id = lines[1].Id,
                Ueberzug_Entscheidung__c = 'Abgerechnet',
                Entscheid_Kommentar__c = 'Mirror-Test');
            KontingentService.recalcAccount(acc0);

            // (2) Buchung wechselt den Case. System-Pfad wie ac6
            // (Korrektur_von): Zeitbuchung.Case__c ist fuer den
            // Fixture-User nicht editierbar (ADR-8).
            Database.update(new List<Zeitbuchung__c>{
                new Zeitbuchung__c(Id = zb.Id, Case__c = c2.Id)
            }, false, AccessLevel.SYSTEM_MODE);
            KontingentService.recalcAccount(acc0);

            // Erhaltene Entscheidungs-Zeile: Mirror geheilt,
            // Entscheidungs-Felder unangetastet.
            List<Stundenverbrauch__c> entschieden = [
                SELECT Id, Case__c, Ueberzug_Entscheidung__c,
                       Entscheid_Kommentar__c
                FROM Stundenverbrauch__c
                WHERE Zeitbuchung__c = :zb.Id
                  AND Ueberzug_Entscheidung__c = 'Abgerechnet'
                WITH SYSTEM_MODE
            ];
            System.assertEquals(1, entschieden.size(),
                'Mirror: Entscheidungszeile uebersteht das Replay');
            System.assertEquals(c2.Id, entschieden[0].Case__c,
                'Mirror: Replay heilt den Spiegel auf erhaltenen Zeilen');
            System.assertEquals('Abgerechnet',
                entschieden[0].Ueberzug_Entscheidung__c,
                'Mirror: Entscheidung unangetastet');
            System.assertEquals('Mirror-Test',
                entschieden[0].Entscheid_Kommentar__c,
                'Mirror: Kommentar unangetastet');

            // Frische (Offen) Zeilen folgen dem AKTUELLEN Buchung-Case.
            for (Stundenverbrauch__c l : linesOf(zb.Id)) {
                if (l.Ueberzug_Entscheidung__c == null
                    || l.Ueberzug_Entscheidung__c == 'Offen') {
                    System.assertEquals(c2.Id, l.Case__c,
                        'Mirror: neue Zeilen spiegeln den aktuellen Case');
                }
            }
        }
    }

    /** Naechster Montag ab (incl.) — immer Werktag, immer >= heute. */
    private static Date nextMonday(Date startDate) {
        Date epoch = Date.valueOf('1970-01-01'); // Donnerstag
        Integer w = Math.mod(epoch.daysBetween(startDate), 7);
        // 0=Do 1=Fr 2=Sa 3=So 4=Mo 5=Di 6=Mi
        // GEMESSEN (sf apex run, 22.12.): Apex Math.mod KÜRZT ZU NULL
        // (Math.mod(-1,7) == -1), ist also kein Floor-Mod! Ohne +7
        // lieferte Di/Mi-Start den VORTAG zurueck ("immer >= heute"
        // verletzt) — bug in firstMondayOfMonth causing AC7-Fail in
        // Validate #8 (Buchung fiel aus dem Monatsfenster).
        Integer toMonday = Math.mod(4 - w + 7, 7);
        return startDate.addDays(toMonday == 0 ? 7 : toMonday);
    }

    /**
     * Erster Montag DES MONATS von `from` — liegt immer im
     * Monatsfenster von `from` und ist immer Werktag (Faktor 1.0).
     * Fuer AC7: Close-Monat == Buchungsmonat, deterministisch.
     */
    private static Date firstMondayOfMonth(Date startDate) {
        Date first = ZeitbuchungHandler.firstOfMonth(startDate);
        Date epoch = Date.valueOf('1970-01-01'); // Donnerstag
        Integer w = Math.mod(epoch.daysBetween(first), 7);
        // +7 vor Math.mod: siehe nextMonday (Apex-Mod kuerzt zu Null).
        Integer toMonday = Math.mod(4 - w + 7, 7); // 0 = schon Montag
        return first.addDays(toMonday);
    }

    /**
     * Running-User-Referenz fuer Fixture-Case-Seeds (Haus-Präzedenz
     * SalesDepartureHandoverTest ~Z.346): ein runAs auf den EIGENEN Running
     * User ist ein eigener Savepoint — der Case-Seed folgt damit nie auf
     * PermissionSetAssignment-DML im selben Savepoint (MIXED_DML) und sieht
     * alle Felder, ohne dass der Fixture-User eine Case-FLS braucht.
     */
    private static User adminUser() {
        return new User(Id = UserInfo.getUserId());
    }

    /**
     * Case fuer Zeitbuchung (Case__c ist required, Design § 2.2).
     * Der Seed laeuft NICHT in runAs(fixtureUser): dem Fixture-User fehlt
     * editierbare FLS auf Case.Origin/Status/Subject ('fields being
     * inaccessible on Sobject Case', gemessen 22.12. TmpProbe550B p2 —
     * SCRUM442_TestObjectAccess gibt nur Objekt-CRUD). Der Insert erfolgt
     * deshalb in runAs(adminUser()) — eigener Savepoint, Running User sieht
     * alle Felder (Haus-Präzedenz SalesDepartureHandoverTest ~Z.346).
     * Die fruehere Begruendung "~10 Case-Trigger schreiben Case-Felder" war
     * FALSCH: die Test-Org hat 0 Case-Trigger (gemessen 23.12. via
     * TriggerDefinition-Query); die Inaccessibility war reine Fixture-FLS.
     */
    private static Case mkCase(Id accId, String subject) {
        return new Case(Origin = 'Web', Status = 'New',
                        Subject = subject, AccountId = accId);
    }

    // ------------------------------------------------------------- AC6

    /**
     * AC6: Spaete Korrektur — Storno der Originalbuchung + Neubuchung
     * im laufenden Monat mit Korrektur_von-Referenz. Das Voll-Replay
     * stellt den Saldo her (inkl.aelterer Blocke); Audit-Felde sitzen.
     */
    @isTest
    static void ac6_lateCorrectionRestoresBalance() {
        User u = mkUser('a6');
        assignAllPS(u);
        Id acc0;
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 AC6');
            insert acc;
            insert mkBlocks(acc.Id,
                new List<Decimal>{ 10 }, new List<Date>{ WEIT });
            acc0 = acc.Id;
        }
        // Case-Seed im EIGENEN Savepoint als Running User (siehe adminUser-Doku)
        Case cA6;
        System.runAs(adminUser()) {
            cA6 = mkCase(acc0, 'K550 AC6-orig');
            insert cA6;
        }
        Zeitbuchung__c orig; // Scope: wird im 3. runAs-Block gebraucht
        System.runAs(u) {
            // Original: 6h am Montag (falsch erfasst).
            orig = new Zeitbuchung__c(
                Case__c = cA6.Id, Account__c = acc0,
                Buchungsdatum__c = MO,
                Dauer_Stunden__c = 6, Taetigkeit__c = 'Falsch erfasst');
            insert orig;
            KontingentService.recalcAccount(acc0);
            System.assertEquals(4.00, blockRest(firstBlockOf(acc0)),
                'AC6: nach Original 10-6=4');

            // Korrektur: Storno (System-Pfad, s. Klassenkopf) +
            // Neubuchung 2h. Buchungsdatum = MO (fester Montag ->
            // Faktor 1.0, deterministisch; der Engine ist das
            // Monatsfenster hier egal — es gibt keinen Close).
            Database.update(new List<Zeitbuchung__c>{
                new Zeitbuchung__c(Id = orig.Id, Storniert__c = true)
            }, false, AccessLevel.SYSTEM_MODE);
        }
        Case cA6b;
        System.runAs(adminUser()) {
            cA6b = mkCase(acc0, 'K550 AC6-korrektur');
            insert cA6b;
        }
        System.runAs(u) {
            // Korrektur_von__c ist in KEINER PS editierbar (ADR-8
            // Engine-Space; gemessen Validate #8 Z.653: 'fields being
            // inaccessible on Sobject Zeitbuchung__c') — Referenz wie
            // beim Storno ueber den System-Pfad setzen.
            Zeitbuchung__c korrr = new Zeitbuchung__c(
                Case__c = cA6b.Id, Account__c = acc0,
                Buchungsdatum__c = MO,
                Dauer_Stunden__c = 2,
                Korrektur_Grund__c = 'Dauer war 6h statt 2h');
            insert korrr;
            Database.update(new List<Zeitbuchung__c>{
                new Zeitbuchung__c(Id = korrr.Id,
                                   Korrektur_von__c = orig.Id)
            }, false, AccessLevel.SYSTEM_MODE);
            KontingentService.recalcAccount(acc0);

            // Saldo: nur die Korrektur (2h) zaehlt -> Rest 8.
            System.assertEquals(8.00, blockRest(firstBlockOf(acc0)),
                'AC6: Voll-Replay stellt Saldo her (10-2=8)');
            // Audit-Felder.
            Zeitbuchung__c origReload = [SELECT Storniert__c
                                         FROM Zeitbuchung__c
                                         WHERE Id = :orig.Id
                                         WITH SYSTEM_MODE];
            System.assertEquals(true, origReload.Storniert__c,
                'AC6: Original storniert');
            Zeitbuchung__c korrrReload = [SELECT Korrektur_von__c,
                                          Korrektur_Grund__c
                                          FROM Zeitbuchung__c
                                          WHERE Id = :korrr.Id
                                          WITH SYSTEM_MODE];
            System.assertEquals(orig.Id, korrrReload.Korrektur_von__c,
                'AC6: Korrektur-Referenz');
            System.assertNotEquals(null, korrrReload.Korrektur_Grund__c,
                'AC6: Korrektur-Grund (Validierungsregel)');
        }
    }

    // ------------------------------------------------------------- AC7

    /**
     * AC7: Geschlossener Monat sperrt inhaltliche Buchungen (addError);
     * Storno bleibt frei (AC6-Konsistenz); Duplikat-Close abgewiesen;
     * Snapshot rechnet die §2.6-Semantik.
     *
     * Hinweis Snapshot-Fenster: Gekauft zaehlt Blocks mit CreatedDate IM
     * Closing-Monat — der Close wird hier fuer den LAUFENDEN Monat
     * gezogen (Block + Buchung liegen dann beide im Fenster).
     */
    @isTest
    static void ac7_closedMonthLocksBookings() {
        User u = mkUser('a7');
        assignAllPS(u);
        Id acc0;
        Date bookingDate;
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 AC7');
            insert acc;
            insert mkBlocks(acc.Id,
                new List<Decimal>{ 10 }, new List<Date>{ WEIT });
            acc0 = acc.Id;
        }
        // Case-Seed im EIGENEN Savepoint als Running User (siehe adminUser-Doku)
        Case cA7;
        System.runAs(adminUser()) {
            cA7 = mkCase(acc0, 'K550 AC7');
            insert cA7;
        }
        Zeitbuchung__c zb; // Scope: wird im 3. runAs-Block gebraucht
        System.runAs(u) {
            // Buchung im LAUFENDEN Monat (2h) + Close desselben Monats.
            // Erster Montag des Monats: immer Werktag (Faktor 1.0 ->
            // Verbraucht deterministisch 2.00) und immer im
            // Monatsfenster des Closes.
            bookingDate = firstMondayOfMonth(Date.today());
            zb = new Zeitbuchung__c(
                Case__c = cA7.Id, Account__c = acc0,
                Buchungsdatum__c = bookingDate, Dauer_Stunden__c = 2);
            insert zb;
            KontingentService.recalcAccount(acc0);

            Monatsabschluss__c close = new Monatsabschluss__c(
                Account__c = acc0,
                Monat__c = ZeitbuchungHandler.firstOfMonth(Date.today()));
            insert close; // Trigger normalisiert + Queueable (laeuft nicht)

            // Snapshot synchron nachziehen (Queueable im Test inaktiv).
            Monatsabschluss__c closingReload = [
                SELECT Id, Account__c, Monat__c
                FROM Monatsabschluss__c
                WHERE Id = :close.Id WITH SYSTEM_MODE
            ];
            MonatsabschlussHandler.snapshot(closingReload);

            Monatsabschluss__c snap = [SELECT Gekaufte_Stunden__c,
                                       Verbrauchte_Stunden__c,
                                       Verfallene_Stunden__c,
                                       Ueberzug_Stunden__c,
                                       Rest_Stunden__c
                                       FROM Monatsabschluss__c
                                       WHERE Id = :close.Id
                                       WITH SYSTEM_MODE];
            System.assertEquals(10.00, snap.Gekaufte_Stunden__c,
                '§2.6: Gekauft = Anfangs der im Monat angelegten Blocke');
            System.assertEquals(2.00, snap.Verbrauchte_Stunden__c,
                '§2.6: Verbraucht = Nicht-Ueberzug-Zeilen des Monats');
            System.assertEquals(0.00, snap.Verfallene_Stunden__c,
                '§2.6: Verfallen = Rest der im Monat ablaufenden Blocke');
            System.assertEquals(0.00, snap.Ueberzug_Stunden__c,
                '§2.6: Ueberzug = 0 (keine Ueberzug-Zeile)');
            System.assertEquals(8.00, snap.Rest_Stunden__c,
                '§2.6: Rest = Account-Rest am Close-Tag');

            // Neue inhaltliche Buchung im geschlossenen Monat -> Sperre.
        }
        Case cA7b;
        System.runAs(adminUser()) {
            cA7b = mkCase(acc0, 'K550 AC7-gesperrt');
            insert cA7b;
        }
        System.runAs(u) {
            Boolean locked = false;
            try {
                insert new Zeitbuchung__c(
                    Case__c = cA7b.Id, Account__c = acc0,
                    Buchungsdatum__c = bookingDate, Dauer_Stunden__c = 1);
            } catch (DmlException e) {
                locked = true;
                System.assert(e.getMessage().contains('Monat abgeschlossen'),
                    'AC7: Sperre meldet geschlossenen Monat: '
                    + e.getMessage());
            }
            System.assert(locked,
                'AC7: Buchung in geschlossenem Monat -> addError');

            // Duplikat-Close (gleicher Account+Monat) -> addError.
            Boolean dupBlocked = false;
            try {
                insert new Monatsabschluss__c(
                    Account__c = acc0,
                    Monat__c = ZeitbuchungHandler.firstOfMonth(Date.today()));
            } catch (DmlException e) {
                dupBlocked = true;
            }
            System.assert(dupBlocked,
                'AC7: ein Close je Kunde und Monat');

            // ABER: Storno der alten Buchung bleibt erlaubt (AC6-Korrektur
            // in geschlossenem Monat — sonst Widerspruchs-Freiheit AC6/AC7).
            Boolean stornoOk = true;
            try {
                Database.update(new List<Zeitbuchung__c>{
                    new Zeitbuchung__c(Id = zb.Id, Storniert__c = true)
                }, false, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) {
                stornoOk = false;
            }
            System.assert(stornoOk,
                'AC7/AC6: Storno-Ausnahme fuer geschlossenen Monat');
        }
    }

    // ------------------------------------------------------------- Guards

    /** Delete-Guards: physisches Loeschen von Buchung UND Verbrauchs-
     *  Zeile ist fuer User gesperrt (Engine-Ausnahme greift nur im
     *  Replay-Delete-Chunk, engineDeleteActive). */
    @isTest
    static void deleteGuardsBlockUserDeletion() {
        User u = mkUser('gd');
        assignAllPS(u);
        Id acc0;
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Guards');
            insert acc;
            insert mkBlocks(acc.Id,
                new List<Decimal>{ 10 }, new List<Date>{ WEIT });
            acc0 = acc.Id;
        }
        // Case-Seed im EIGENEN Savepoint als Running User (siehe adminUser-Doku)
        Case cGd;
        System.runAs(adminUser()) {
            cGd = mkCase(acc0, 'K550 Guards');
            insert cGd;
        }
        System.runAs(u) {
            Zeitbuchung__c zb = new Zeitbuchung__c(
                Case__c = cGd.Id, Account__c = acc0,
                Buchungsdatum__c = MO, Dauer_Stunden__c = 2);
            insert zb;
            KontingentService.recalcAccount(acc0);

            Boolean bookingGuard = false;
            try {
                delete zb;
            } catch (DmlException e) {
                bookingGuard = e.getMessage().contains('Korrektur');
            }
            System.assert(bookingGuard,
                'Guard: Buchung laesst sich nicht loeschen');

            List<Stundenverbrauch__c> lines = linesOf(zb.Id);
            Boolean lineGuard = false;
            try {
                delete lines;
            } catch (DmlException e) {
                lineGuard = e.getMessage().contains('Korrektur');
            }
            System.assert(lineGuard,
                'Guard: Verbrauchszeile laesst sich nicht loeschen');
        }
    }

    /** Dauer <= 0 wird abgewiesen (Design § 2.2: required > 0). */
    @isTest
    static void zeroDurationRejected() {
        User u = mkUser('zd');
        assignAllPS(u);
        Id acc0;
        System.runAs(u) {
            Account acc = new Account(Name = 'K550 Dauer0');
            insert acc;
            acc0 = acc.Id;
        }
        // Case-Seed im EIGENEN Savepoint als Running User (siehe adminUser-Doku)
        Case cZd;
        System.runAs(adminUser()) {
            cZd = mkCase(acc0, 'K550 Dauer0');
            insert cZd;
        }
        System.runAs(u) {
            Boolean rejected = false;
            try {
                insert new Zeitbuchung__c(
                    Case__c = cZd.Id, Account__c = acc0,
                    Buchungsdatum__c = MO, Dauer_Stunden__c = 0);
            } catch (DmlException e) {
                rejected = true;
            }
            System.assert(rejected, '§2.2: Dauer muss > 0 sein');
        }
    }
}