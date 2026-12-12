/**
 * [SCRUM-527] ForecastRecalcService — Kern des Recompute: Opportunities ->
 * Forecast_Line__c-Zeilen (Rep + Manager-Rollups) + Share-Maintenance.
 *
 * ADR-3: laeuft NUR asynchron (ForecastRecalcBatch / ForecastRebuilder) im
 * System-Kontext (without sharing) — Trigger-/Service-DML lief sonst im FLS-
 * Modus des agierenden Users (SCRUM-505 Befund) und ein Rep mit nur Read-PS
 * koennte keine Systemwrites ausloesen.
 *
 * Rechenregel (eine Definition, house-Muster CaseOpenCountTrigger):
 *   Basis(v, q)   = Personaldielen von v in Quartal q aus EINER GROUP-BY-SOQL:
 *                   won       = Closed Won
 *                   committed = Is_Committed__c=true ohne Closed Lost (AC4)
 *                   best      = offene Stages (weder won noch lost)
 *   adjusted(v, q)= Override von v (nur Leaf-Reps haben Overrides) sonst Basis
 *   Zeile(x, q)   = Summe adjusted(v, q) ueber ALLE v im Subtree(x)
 *                   (Subject_Type='Manager' wenn x Kinder hat, sonst 'Rep';
 *                    eine Zeile je User x Quartal — Manager-Zeile schliesst
 *                    eigene Deals ein, damit Director-Summen nicht doppeln)
 *
 * Governor (Design): 1 User-SOQL + 1 Aggregations-SOQL + 1 Line-SOQL +
 * 1 Share-SOQL + Line-Upsert + Share-Insert pro Chunk — kein SOQL im Loop.
 *
 * Idempotent: Upsert ueber Unique_Key__c (External ID); ein zweiter Lauf mit
 * unveraenderten Opportunities schreibt die selben Werte (technisches AK 5).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
public without sharing class ForecastRecalcService {

    /** Chunk-Groesse (User pro Batch-Scope), Design: 200er-Chunks. */
    public static final Integer CHUNK = 200;

    private static final String STAGE_WON = 'Closed Won';
    private static final String STAGE_LOST = 'Closed Lost';
    private static final String TYPE_REP = 'Rep';
    private static final String TYPE_MANAGER = 'Manager';

    /**
     * Rechnet alle Zeilen der betroffenen User NEU (alle 8 Scope-Quartale,
     * nicht nur das betroffene Quartal — CloseDate-Verschiebung und
     * Owner-Wechsel fallen damit automatisch richtig aus) plus alle Zeilen
     * ihrer Manager-Vorfahren, und pflegt die manuellen Shares aufwaerts.
     *
     * @param affectedUsers User-Ids, deren Deals sich geaendert haben
     *                      (Trigger: alt UND neu bei Owner-Wechsel).
     */
    public static void recompute(Set<Id> affectedUsers) {
        if (affectedUsers == null || affectedUsers.isEmpty()) {
            return;
        }

        // 1. User-Welt einmal je Transaktion (kein SOQL im Loop).
        Map<Id, User> userMap = new Map<Id, User>([SELECT Id, ManagerId FROM User]);
        Map<Id, Set<Id>> childMap = new Map<Id, Set<Id>>();
        for (User u : userMap.values()) {
            if (u.ManagerId != null) {
                if (!childMap.containsKey(u.ManagerId)) {
                    childMap.put(u.ManagerId, new Set<Id>());
                }
                childMap.get(u.ManagerId).add(u.Id);
            }
        }

        // 2. Zu rechnende Zeilen-User = betroffene User + ihre Vorfahren
        //    (aendert ein Rep seine Deals, aendern sich alle Rollups ueber ihm).
        Set<Id> lineUsers = new Set<Id>();
        Map<Id, List<Id>> ancestorsByUser = new Map<Id, List<Id>>();
        for (Id u : affectedUsers) {
            lineUsers.add(u);
            List<Id> anc = ForecastGuard.ancestorsOf(u, userMap);
            ancestorsByUser.put(u, anc);
            lineUsers.addAll(anc);
        }

        // 3. Basis-Betraege: EINE Aggregations-SOQL ueber die Opportunities
        //    aller User, deren Subtree in eine zu rechnende Zeile einfliesst.
        Set<Id> baseUsers = new Set<Id>();
        for (Id x : lineUsers) {
            baseUsers.addAll(ForecastGuard.subtreeOf(x, childMap));
        }
        Map<String, Decimal> baseWon = new Map<String, Decimal>();
        Map<String, Decimal> baseCommitted = new Map<String, Decimal>();
        Map<String, Decimal> baseBest = new Map<String, Decimal>();
        // tmpVar1-Fix (SCRUM-527 Drift-Gate, 2026-12-12): bind-freier
        // Query-String + SYSTEM_MODE (House-Pattern ForecastFreezeBatch).
        // Gemessen: Inline-SOQL mit :scopeStart()/:scopeEnd()-Binds wirft
        // unter der Prod-Drift-Gate "Variable does not exist: tmpVar1" —
        // API v67 "secure by default" laesst DB-Operationen im USER-MODE
        // laufen; der Recompute ist aber ein System-Dienst (without sharing,
        // async, ADR-3) und muss die Scope-Aggregation systemweit sehen.
        // Database.query, NICHT getQueryLocator — Aggregate ist mit Locator
        // verboten (Apex-Docs). Date-Literale ueber String.valueOf(date):
        // GEMESSEN (Run 707WU00001ZzVl0 + Anonymous-Probe) liefert
        // Date.toString() 'YYYY-MM-DD 00:00:00' — SOQLs Date-Literal-Parser
        // wirft dann "unexpected token: '00'". String.valueOf(date) gibt
        // dagegen das saubere 'YYYY-MM-DD' zurueck (Probe Zeile 3). Nicht
        // Date.format('yyyy-MM-dd') — Date hat kein format(String).
        // Memory-Filter gegen baseUsers bleibt wie bisher (kein Bind noetig).
        String aggSoql =
                'SELECT OwnerId, CALENDAR_YEAR(CloseDate) yr, '
              + 'CALENDAR_QUARTER(CloseDate) qn, StageName, '
              + 'Is_Committed__c committedFlag, SUM(Amount) total '
              + 'FROM Opportunity '
              + 'WHERE CloseDate >= ' + String.valueOf(ForecastGuard.scopeStart())
              + ' AND CloseDate <= ' + String.valueOf(ForecastGuard.scopeEnd())
              + ' GROUP BY OwnerId, CALENDAR_YEAR(CloseDate), '
              + 'CALENDAR_QUARTER(CloseDate), StageName, Is_Committed__c';
        for (SObject so : Database.query(aggSoql, AccessLevel.SYSTEM_MODE)) {
            AggregateResult ar = (AggregateResult) so;
            Id ownerId = (Id) ar.get('OwnerId');
            if (!baseUsers.contains(ownerId)) {
                continue; // Memory-Filter statt IN :Collection
            }
            String uid = String.valueOf(ownerId);
            String qk = String.valueOf(ForecastGuard.toInteger(ar.get('yr')))
                      + '-Q' + String.valueOf(ForecastGuard.toInteger(ar.get('qn')));
            String stage = (String) ar.get('StageName');
            Boolean committedFlag = (Boolean) ar.get('committedFlag');
            Decimal total = ForecastGuard.toDecimal(ar.get('total'));
            String key = uid + '|' + qk;
            if (stage == STAGE_WON) {
                baseWon.put(key, (baseWon.containsKey(key) ? baseWon.get(key) : 0) + total);
            }
            if (committedFlag == true && stage != STAGE_LOST) {
                baseCommitted.put(key, (baseCommitted.containsKey(key) ? baseCommitted.get(key) : 0) + total);
            }
            if (stage != STAGE_WON && stage != STAGE_LOST) {
                baseBest.put(key, (baseBest.containsKey(key) ? baseBest.get(key) : 0) + total);
            }
        }

        // 4. Bestehende Zeilen der relevanten User (Override-Werte fuer den
        //    Rollup + Erhaltung der Override-Felder beim Upsert).
        List<String> scopeQuarters = ForecastGuard.scopeQuarterKeys();
        Set<String> relevantKeys = new Set<String>();
        Map<Id, String> typeByUser = new Map<Id, String>();
        for (Id x : baseUsers) {
            String type = childMap.containsKey(x) && !childMap.get(x).isEmpty()
                    ? TYPE_MANAGER : TYPE_REP;
            typeByUser.put(x, type);
            for (String q : scopeQuarters) {
                relevantKeys.add(x + '|' + type + '|' + q);
            }
        }
        // tmpVar1: kein Collection-Bind — Forecast_Line__c ist klein
        // (Quartiere x User), voller Scan + Memory-Filter. SYSTEM_MODE
        // (Fix#2, decision #60 — recompute ist ein echter System-Service):
        // der Trigger-Batch laeuft unter API 67 als EINREIHENDER User; ohne
        // SYSTEM_MODE scheitert Query/Upsert am FLS-Wall (Prod-Befund
        // SCRUM-527) — und Manager_Chain__c ist fuer den CI-User unbeschriftet.
        Map<String, Forecast_Line__c> existingByKey = new Map<String, Forecast_Line__c>();
        for (Forecast_Line__c l : Database.query(
                'SELECT Id, Unique_Key__c, Manager_Chain__c, '
                + 'Override_Committed_Amount__c, Override_Reason__c, '
                + 'Override_By__c, Override_Date__c '
                + 'FROM Forecast_Line__c',
                AccessLevel.SYSTEM_MODE)) {
            if (relevantKeys.contains(l.Unique_Key__c)) {
                existingByKey.put(l.Unique_Key__c, l);
            }
        }

        // 5. Zeilenwerte rechnen + Upsert (bypass: computed Felder sind nur
        //    systemseitig aenderbar — ForecastLineTrigger).
        List<Forecast_Line__c> toUpsert = new List<Forecast_Line__c>();
        for (Id x : lineUsers) {
            String type = typeByUser.containsKey(x) ? typeByUser.get(x)
                    : (childMap.containsKey(x) && !childMap.get(x).isEmpty()
                        ? TYPE_MANAGER : TYPE_REP);
            Set<Id> sub = ForecastGuard.subtreeOf(x, childMap);
            // Fix#3b (AC11): Manager-Kette pro User einmal serialisieren —
            // wird bei NEUANLAGE der Zeile eingefroren (siehe unten).
            String xChain = ForecastGuard.serializeChain(
                    ancestorsByUser.containsKey(x)
                            ? ancestorsByUser.get(x)
                            : ForecastGuard.ancestorsOf(x, userMap));
            for (String q : scopeQuarters) {
                String uk = x + '|' + type + '|' + q;
                Forecast_Line__c ex = existingByKey.get(uk);
                Forecast_Line__c line = new Forecast_Line__c(
                    Unique_Key__c = uk,
                    Subject__c = x,
                    Subject_Type__c = type,
                    Quarter_Key__c = q,
                    Quarter_Year__c = Integer.valueOf(q.substringBefore('-')),
                    Quarter_Number__c = Integer.valueOf(q.substringAfter('-Q'))
                );
                Decimal won = 0;
                Decimal committed = 0;
                Decimal best = 0;
                for (Id v : sub) {
                    String bk = v + '|' + q;
                    won += baseWon.containsKey(bk) ? baseWon.get(bk) : 0;
                    best += baseBest.containsKey(bk) ? baseBest.get(bk) : 0;
                    // adjusted committed: Override nur wenn v eine FREMDE
                    // Leaf-Re-Zeile im Subtree mit Override hat. Die eigene
                    // Zeile (v == x) nutzt immer den rohen base-Wert — das
                    // Original bleibt neben dem Override sichtbar (Design,
                    // AC9-Test); der Override wirkt nur in die Rollup-Zeilen
                    // der Vorfahren. (Manager zeilen sind nie overrides.)
                    Decimal base = baseCommitted.containsKey(bk) ? baseCommitted.get(bk) : 0;
                    Decimal adjusted = base;
                    if (v != x && typeByUser.containsKey(v) && typeByUser.get(v) == TYPE_REP) {
                        Forecast_Line__c vLine = existingByKey.get(v + '|' + TYPE_REP + '|' + q);
                        if (vLine != null && vLine.Override_Committed_Amount__c != null) {
                            adjusted = vLine.Override_Committed_Amount__c;
                        }
                    }
                    committed += adjusted;
                }
                line.Won_Amount__c = won;
                line.Committed_Amount__c = committed;
                line.Best_Case_Amount__c = best;
                line.OwnerId = x;
                // Override-Felder erhalten (Recompute aendert sie nie).
                if (ex != null) {
                    line.Id = ex.Id;
                    line.Override_Committed_Amount__c = ex.Override_Committed_Amount__c;
                    line.Override_Reason__c = ex.Override_Reason__c;
                    line.Override_By__c = ex.Override_By__c;
                    line.Override_Date__c = ex.Override_Date__c;
                }
                // Fix#3b (AC11): Manager-Kette persistieren — bestehende Zeilen
                // behalten ihre eingefrorene Kette (ein Manager-Wechsel haengt
                // Vergangenheits-Sichtbarkeit nicht um); leere Kette (Altbestand
                // vor Deployment) wird einmalig nachgepflegt.
                line.Manager_Chain__c = (ex != null && ex.Manager_Chain__c != null)
                        ? ex.Manager_Chain__c : xChain;
                toUpsert.add(line);
            }
        }

        ForecastGuard.bypass = true;
        try {
            if (!toUpsert.isEmpty()) {
                // Fix#2/decision #60: System-Service — API 67 User-Mode-Default
                // würde den Upsert als einreichenden User ausführen (FLS-Wall).
                Database.upsert(toUpsert, false, System.AccessLevel.SYSTEM_MODE);
            }
        } finally {
            ForecastGuard.bypass = false;
        }

        // 6. Share-Maintenance: nur aufwaerts (ADR-4), nur fehlende Shares
        //    einfügen — KEINE Revocation bei User-Wechsel (Design: Historie
        //    bleibt fuer die damalige Fuehrungskraft lesbar, AC11).
        maintainShares(toUpsert, lineUsers, ancestorsByUser, userMap);
    }

    /**
     * Apex-managed Shares (RowCause Forecast_Hierarchy__c) entlang der
     * PERSISTIERTEN Manager-Kette der Zeile (Manager_Chain__c, Fix#3b/AC11):
     * Rep-Zeile -> Edit an jeden Vorfahren; Manager-Zeile -> Read an jeden
     * Vorfahren. Diff gegen bestehende Shares, nur Luecken einfügen.
     */
    @TestVisible
    private static void maintainShares(List<Forecast_Line__c> lines,
                                       Set<Id> lineUsers,
                                       Map<Id, List<Id>> ancestorsByUser,
                                       Map<Id, User> userMap) {
        // Ancestors je Zeilen-User bereithalten (betroffene User haben sie;
        // Vorfahren von Vorfahren werden nicht neu gebraucht — deren Zeilen
        // wurden bereits in diesem oder einem frueheren Lauf geshared).
        Map<Id, List<Id>> ancestors = new Map<Id, List<Id>>();
        for (Id u : lineUsers) {
            if (!ancestors.containsKey(u)) {
                ancestors.put(u, ancestorsByUser.containsKey(u)
                        ? ancestorsByUser.get(u)
                        : ForecastGuard.ancestorsOf(u, userMap));
            }
        }

        Set<Id> lineIds = new Set<Id>();
        for (Forecast_Line__c l : lines) {
            if (l.Id != null) {
                lineIds.add(l.Id);
            }
        }
        if (lineIds.isEmpty()) {
            return;
        }

        // Bestehende Shares der betroffenen Zeilen (1 SOQL) — inklusive der
        // Alt-Shares mit RowCause 'Manual' (Migration: bestehende Paare
        // bleiben bestehen, NEUE Shares laufen ueber den Apex-Sharing-Reason).
        // tmpVar1 (SCRUM-487/488): kein Collection-Bind — Line-Share-Tabelle
        // ist klein, voller Scan + Memory-Filter.
        Set<String> existing = new Set<String>();
        for (Forecast_Line__Share s : Database.query(
                'SELECT ParentId, UserOrGroupId FROM Forecast_Line__Share '
                + 'WHERE RowCause IN (\'Manual\', \'Forecast_Hierarchy__c\')',
                AccessLevel.SYSTEM_MODE)) {
            if (lineIds.contains(s.ParentId)) {
                existing.add(s.ParentId + '|' + s.UserOrGroupId);
            }
        }

        List<Forecast_Line__Share> toInsert = new List<Forecast_Line__Share>();
        for (Forecast_Line__c l : lines) {
            if (l.Id == null) {
                continue; // Failed Upsert — naechster Lauf heilt
            }
            // Fix#3b (AC11): Shares folgen der PERSISTIERTEN Kette der Zeile —
            // nicht dem aktuellen ManagerId. Ein Manager-Wechsel haengt die
            // Vergangenheits-Sichtbarkeit nicht um. Nur Zeilen mit leerer
            // Kette (Altbestand vor Deployment) fallen auf die Live-Kette zurueck.
            List<Id> anc = ForecastGuard.parseChain(l.Manager_Chain__c);
            if (anc.isEmpty()) {
                anc = ancestors.containsKey(l.Subject__c)
                        ? ancestors.get(l.Subject__c)
                        : ForecastGuard.ancestorsOf(l.Subject__c, userMap);
            }
            String access = l.Subject_Type__c == TYPE_REP ? 'Edit' : 'Read';
            for (Id a : anc) {
                String pairKey = l.Id + '|' + a;
                if (existing.contains(pairKey)) {
                    continue;
                }
                existing.add(pairKey); // Dubletten im selben Lauf vermeiden
                toInsert.add(new Forecast_Line__Share(
                    ParentId = l.Id,
                    UserOrGroupId = a,
                    RowCause = Schema.Forecast_Line__Share.RowCause.Forecast_Hierarchy__c,
                    AccessLevel = access
                ));
            }
        }
        if (!toInsert.isEmpty()) {
            // Apex-managed Sharing erfordert Modify All Data (house:
            // DiscountApprovalService) — API 67: DML laeuft im User-Mode-Default.
            Database.insert(toInsert, false, System.AccessLevel.SYSTEM_MODE);
        }
    }
}