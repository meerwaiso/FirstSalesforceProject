/**
 * [SCRUM-550] AC11 — Migrations-Mechanismus mit Fixture-CSV
 * (Design ADR-6/U3: „Mechanismus vorhanden + Test-Import mit
 * Fixtures grün"; die echte Excel-Datei liefert der User zum Release).
 *
 * Bewiesene Mechanismus-Teile:
 *  1. Fixture-CSV (Spec-Spalten Account_External_Id|Anfangs_Stunden|
 *     Rest_Stunden|Ablaufdatum) wird zeilenweise geparst und als
 *     Stundenblock mit Aus_Altdaten_Import__c=true angelegt.
 *  2. Verifikations-Query: Anzahl + Summen (Anfangs/Rest) gegen die
 *     CSV-Stichtwerte — Zählregel: 0 Records = ungeprüft, daher
 *     expliziter Count-Assert > 0.
 *  3. Notify-Job: Import-Blöcke werden NIE markiert (Sperre).
 *  4. Monatsabschluss-Snapshot: Import-Blöcke zählen NICHT zu
 *     „Gekauft" (Design § 2.6), Verfallen zählt sie dagegen.
 *
 * Abweichung Fixture vs. Prod-Spec: Die Test-Org hat auf Account KEIN
 * External-Id- und kein Unique-Feld (gemessen 22.12.2026 via describe:
 * externalId=[]/unique=[]). Der Fixture-Import matcht daher ueber
 * Account-NAME; der echte Import-Pfad (Data Loader / sf data upsert,
 * < 10k Zeilen) ist im PR-Dokumentations-Teil beschrieben.
 *
 * House-Shape: Setup-DML (User + PSA) strikt VOR dem runAs-Block
 * (MIXED_DML), fachliches DML INNERHALB System.runAs, EIN
 * startTest/stopTest-Paar pro Methode (Notify-Methode), Testdaten
 * deterministisch relativ zu Date.today().
 *
 * @author developer-agent
 * @date 2026-12-22
 */
@isTest
private class SCRUM550MigrationTest {

    /** Fixture-CSV — Spec-Format aus ADR-6 (Pipe-Separator). */
    private static final String CSV =
        'Account_External_Id|Anfangs_Stunden|Rest_Stunden|Ablaufdatum\n'
      + 'K550 Mig Alpha|50|42|2027-03-31\n'
      + 'K550 Mig Alpha|30|30|' + String.valueOf(Date.today()) + '\n'
      + 'K550 Mig Beta|20|5|2027-12-31\n';

    /** Alpha: 50+30 = 80 Anfangs, 42+30 = 72 Rest, 2 Zeilen.
     *  Beta:  20 Anfangs, 5 Rest, 1 Zeile. */
    private static final Decimal ALPHA_ANFANGS = 80;
    private static final Decimal ALPHA_REST = 72;
    private static final Decimal BETA_ANFANGS = 20;
    private static final Decimal BETA_REST = 5;
    private static final Integer TOTAL_ROWS = 3;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        String alias = ('k550m' + tag).length() > 8
            ? ('k550m' + tag).substring(0, 8) : ('k550m' + tag);
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Kontingent' + tag,
            Alias = alias,
            Email = 's550m' + tag + '_' + stamp + '@example.invalid',
            Username = 's550m' + tag + '_' + stamp + '@example.invalid',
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
        // (Haus-Prezedenz 547/EngineTest).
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

    /**
     * Fixture-Import: parst die CSV und legt je Zeile einen
     * Stundenblock mit Aus_Altdaten_Import__c=true an. Rest-Stunden
     * sind Engine-Space -> SYSTEM_MODE (ADR-1), wie im echten Pfad
     * (Import-Tool schreibt mit integrations-user-Rechten).
     */
    private static List<Id> importCsv(Id alphaId, Id betaId) {
        List<Id> blockIds = new List<Id>();
        List<String> lines = CSV.split('\n');
        for (Integer i = 1; i < lines.size(); i++) { // Zeile 0 = Header
            List<String> cols = lines[i].split('\\|');
            String acctName = cols[0];
            Decimal anfangs = Decimal.valueOf(cols[1]);
            Decimal rest = Decimal.valueOf(cols[2]);
            Date ablauf = Date.valueOf(cols[3]);
            Id accId = acctName == 'K550 Mig Alpha' ? alphaId : betaId;
            Stundenblock__c b = new Stundenblock__c(
                Account__c = accId,
                Anfangs_Stunden__c = anfangs,
                Ablaufdatum__c = ablauf,
                Aus_Altdaten_Import__c = true);
            insert b;
            blockIds.add(b.Id);
            // Engine-Space-Feld nach dem Trigger-Init (Rest=Anfangs)
            // ueberschreiben — Simulation des Import-Tools:
            Database.update(new List<Stundenblock__c>{
                new Stundenblock__c(Id = b.Id, Rest_Stunden__c = rest)
            }, false, AccessLevel.SYSTEM_MODE);
        }
        return blockIds;
    }

    // ------------------------------------------------- 1+2: Import + Verifikation

    /**
     * Mechanismus-Teile 1+2: CSV-Zeilen -> Blocks mit Import-Flag;
     * Verifikations-Query zaehlt und summiert gegen die CSV-Stichtwerte
     * (Zählregel: Count > 0, sonst waer das Kriterium ungeprueft).
     */
    @isTest
    static void csvImport_createsFlaggedBlocks_verificationSums() {
        User u = mkUser('m1');
        assignAllPS(u);
        System.runAs(u) {
            Account alpha = new Account(Name = 'K550 Mig Alpha');
            insert alpha;
            Account beta = new Account(Name = 'K550 Mig Beta');
            insert beta;

            List<Id> ids = importCsv(alpha.Id, beta.Id);
            System.assertEquals(TOTAL_ROWS, ids.size(),
                'Jede CSV-Zeile (ohne Header) -> ein Block');

            // Verifikations-Query (Zählregel: > 0):
            AggregateResult[] agg = [
                SELECT Account__c,
                       COUNT(Id) anzahl,
                       SUM(Anfangs_Stunden__c) sumAnfangs,
                       SUM(Rest_Stunden__c) sumRest
                FROM Stundenblock__c
                WHERE Id IN :ids
                  AND Aus_Altdaten_Import__c = true
                WITH SYSTEM_MODE
                GROUP BY Account__c
            ];
            System.assertEquals(2, agg.size(), 'beide Accounts vertreten');
            Decimal sumAnfangs = 0;
            Decimal sumRest = 0;
            Integer alphaRows = 0;
            Integer betaRows = 0;
            for (AggregateResult ar : agg) {
                String acct = (String) ar.get('Account__c');
                Decimal anfangs = (Decimal) ar.get('sumAnfangs');
                Decimal rest = (Decimal) ar.get('sumRest');
                if (acct == alpha.Id) {
                    alphaRows = Integer.valueOf(ar.get('anzahl'));
                    System.assertEquals(2, alphaRows, 'Alpha: 2 CSV-Zeilen');
                    System.assertEquals(ALPHA_ANFANGS, anfangs,
                        'Alpha-Summe Anfangs = 50+30');
                    System.assertEquals(ALPHA_REST, rest,
                        'Alpha-Summe Rest = 42+30');
                } else {
                    System.assertEquals(beta.Id, acct,
                        'Aggregat nur fuer die beiden Fixture-Accounts');
                    betaRows = Integer.valueOf(ar.get('anzahl'));
                    System.assertEquals(1, betaRows, 'Beta: 1 CSV-Zeile');
                    System.assertEquals(BETA_ANFANGS, anfangs);
                    System.assertEquals(BETA_REST, rest);
                }
                sumAnfangs += anfangs;
                sumRest += rest;
            }
            System.assertEquals(TOTAL_ROWS, alphaRows + betaRows,
                'Count-Assert: alle CSV-Zeilen importiert (Zählregel >0)');
            System.assertEquals(ALPHA_ANFANGS + BETA_ANFANGS, sumAnfangs,
                'Gesamtsumme Anfangs gegen CSV-Stichtag');
            System.assertEquals(ALPHA_REST + BETA_REST, sumRest,
                'Gesamtsumme Rest gegen CSV-Stichtag');
        }
    }

    // ------------------------------------------------- 3: Notify-Sperre

    /**
     * Mechanismus-Teil 3: Nach CSV-Import darf der Notify-Job KEINE
     * Markierung setzen — auch nicht bei fast leerem Rest oder Ablauf
     * heute (die Import-Zeile 2 laeuft genau heute ab und hat 100 %
     * Rest; zeile 1 hat 42/50 = 84 % — beide Schwellen wuerden an
     * einem NICHT-importierten Block feuern, hier bewusst nicht).
     */
    @isTest
    static void csvImport_notifyJobNeverMarks() {
        User u = mkUser('m2');
        assignAllPS(u);
        System.runAs(u) {
            Account alpha = new Account(Name = 'K550 Mig Notify');
            insert alpha;
            // Import-Block mit heute ablaufendem Datum (Ablauf-Schwelle
            // wuerde bei 30-Tage-Default unbedingt feuern) und kleinem
            // Rest (Low-Stock wuerde feuern) — Import-Sperpe muss
            // BEIDE Schwellen blockieren:
            insert new List<Stundenblock__c>{
                new Stundenblock__c(
                    Account__c = alpha.Id,
                    Anfangs_Stunden__c = 100,
                    Ablaufdatum__c = Date.today(),
                    Aus_Altdaten_Import__c = true)
            };
            Database.update(new List<Stundenblock__c>{
                new Stundenblock__c(Id = [SELECT Id FROM Stundenblock__c
                                          WHERE Account__c = :alpha.Id
                                          WITH SYSTEM_MODE LIMIT 1].Id,
                                    Rest_Stunden__c = 10)
            }, false, AccessLevel.SYSTEM_MODE);

            Test.startTest();
            Database.executeBatch(new KontingentNotifyJob(),
                                  KontingentNotifyJob.DEFAULT_BATCH_SIZE);
            Test.stopTest();

            Stundenblock__c b = [SELECT Notify_Low_Stock__c, Notify_Ablauf__c
                                 FROM Stundenblock__c
                                 WHERE Account__c = :alpha.Id
                                 WITH SYSTEM_MODE LIMIT 1];
            System.assertEquals(null, b.Notify_Low_Stock__c,
                'AC11: Import-Block nie benachrichtigt (Low-Stock)');
            System.assertEquals(null, b.Notify_Ablauf__c,
                'AC11: Import-Block nie benachrichtigt (Ablauf)');
        }
    }

    // ------------------------------------------------- 4: Snapshot-Semantik

    /**
     * Mechanismus-Teil 4 (Design § 2.6): Import-Blocks zaehlen im
     * Monatsabschluss-Snapshot NICHT zu „Gekauft" — sie sind keine
     * Neukaufe des Monats. „Verfallen" zählt sie dagegen (Ablaufdatum
     * im Monat). Snapshot wird direkt aufgerufen (public fuer Tests),
     * damit deterministisch — der Queueable-Pfad ist in AC7 gedeckt.
     */
    @isTest
    static void csvImport_snapshotExcludesFromBought() {
        User u = mkUser('m3');
        assignAllPS(u);
        System.runAs(u) {
            Account alpha = new Account(Name = 'K550 Mig Snapshot');
            insert alpha;
            // Import-Block, der IM aktuellen Monat ablaeuft:
            insert new Stundenblock__c(
                Account__c = alpha.Id,
                Anfangs_Stunden__c = 100,
                Ablaufdatum__c = Date.today(),
                Aus_Altdaten_Import__c = true);
            Database.update(new List<Stundenblock__c>{
                new Stundenblock__c(
                    Id = [SELECT Id FROM Stundenblock__c
                          WHERE Account__c = :alpha.Id
                          WITH SYSTEM_MODE LIMIT 1].Id,
                    Rest_Stunden__c = 7)
            }, false, AccessLevel.SYSTEM_MODE);

            Monatsabschluss__c closing = new Monatsabschluss__c(
                Account__c = alpha.Id,
                Monat__c = ZeitbuchungHandler.firstOfMonth(Date.today()));
            insert closing; // Trigger: Normalisierung + Guard + Queueable

            MonatsabschlussHandler.snapshot(
                [SELECT Id, Account__c, Monat__c FROM Monatsabschluss__c
                 WHERE Id = :closing.Id WITH SYSTEM_MODE LIMIT 1]);

            Monatsabschluss__c s = [
                SELECT Gekaufte_Stunden__c, Verfallene_Stunden__c
                FROM Monatsabschluss__c
                WHERE Id = :closing.Id WITH SYSTEM_MODE LIMIT 1];
            System.assertEquals(0.00, s.Gekaufte_Stunden__c,
                'AC11/§2.6: Import-Block ist kein Neukauf des Monats');
            System.assertEquals(7.00, s.Verfallene_Stunden__c,
                '§2.6: Verfallen zaehlt Import-Block (Ablauf im Monat)');
        }
    }
}