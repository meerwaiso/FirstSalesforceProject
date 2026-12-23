/**
 * [SCRUM-550] KontingentService — die Voll-Replay-Engine (ADR-3) für die
 * vorverkauften Servicestunden.
 *
 * recalcAccount(accountId) replayt ALLE gültigen Buchungen des Kunden in
 * (Buchungsdatum, CreatedDate)-Reihenfolge über alle Consumptions-fähigen
 * Blöcke und schreibt das Ergebnis deterministisch:
 *   - Block-Rest-Stunden (Voll-Replay statt inkrementell: AC6 verlangt,
 *     dass eine verspätete Korrektur den Saldo inkl. älterer Blöcke
 *     wiederherstellt — nur ein Replay aller Buchungen ist dazu korrekt),
 *   - Verbrauchszeilen (Delete+Insert der Replay-Zeilen je Buchung; Zeilen
 *     mit Ueberzug_Entscheidung__c != Offen bleiben erhalten — Design
 *     ADR-3 Schritt 5 „Vereinfachung"),
 *   - Account-Summenfelder (AC8).
 *
 * Consumption-Ordnung je Buchung (ADR-4): EIGENE Blöcke des Kunden
 * (Ablauf aufsteigend — AC2 „frühest ablaufend zuerst"), dann Ahnen-
 * Blöcke mit Konzern_Erlaubnis__c=true (ab nächstem Vorfahren aufwärts,
 * je Ebene Ablauf aufsteigend). „Eigene Stunden der Tochter gehen immer
 * vor" = eigene Blöcke werden vor JEDEM Eltern-Block verbraucht.
 * Je Block nur bis Ablaufdatum >= Buchungsdatum und bis Rest erschöpft.
 * Ungedeckte Zeit -> Überzug-Zeile (ADR-5: immer, unabhängig von der
 * Case-Priorität).
 *
 * Überzug-Entscheidungen (AC5, Design 2.3):
 *   - Vom_Block_abgezogen: die Überzug-Stunden werden vom nächsten
 *     aktiven Block verrechnet (frühester Ablauf zuerst, Rest > 0),
 *     in LastModifiedDate-Reihenfolge. Die Überzug-Zeile selbst bleibt
 *     als Audit-Artefakt erhalten.
 *   - Erlasst: Stunden verfallen ohne Verbrauch (Zeile bleibt).
 *   - Abgerechnet: nur Status, keine Rechnungs-Artefakte in SF.
 *
 * Faktor (U1/AC3): Samstag/Sonntag oder Feiertag (Feiertag__c-Liste,
 * ein Query vor der Schleife) -> 1.50, sonst 1.00. Die effective-Stunden
 * = Dauer * Faktor.
 *
 * SYSTEM_MODE (ADR-1, API 67 User Mode): alle Queries und das gesamte
 * DML laufen explizit im Systemkontext — die Engine muss service-
 verwaltete Felder auch für User ohne Edit-FLS schreiben können.
 * DML-Chunks 50 (Haus SCRUM-497/521). Kein SOQL in Schleifen (ADR-9).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
public without sharing class KontingentService {

    /** Ancestor-Walk-Tiefenbegrenzung wie Haus 521 (100-Query-Budget geteilt). */
    public static final Integer DEPTH_CAP = 50;

    /** DML-Chunk-Größe (Haus SCRUM-497/521). */
    public static final Integer DML_CHUNK = 50;

    /** Queueable-Payload-Chunk (Haus 521: 2000 Ids pro Job, gekettet). */
    public static final Integer JOB_CHUNK = 2000;

    /**
     * Setzt die Engine WAHrend ihres Delete-DML (Replay-Zeilen-Ersatz) und
     * wird von StundenverbrauchHandler.checkDeleteGuard gelesen: der
     * Delete-Guard (§ 2.2/2.3) darf USER-Loeschungen blockieren, aber
     * nicht den Engine-eigenen Delete+Insert. Das Flag ist bewusst
     * eng gefasst (nur um den Delete-Chunk herum), damit fremde
     * Firinge nicht konsumiert werden (Memory 530).
     */
    @TestVisible
    public static Boolean engineDeleteActive = false;

    /** Wochenende/Feiertag-Faktor (U1). */
    public static final Decimal FAKTOR_ERHOEHT = 1.50;
    public static final Decimal FAKTOR_NORMAL = 1.00;

    /**
     * Replay-Ergebnis eines Kunden — intern für Tests/Analyse (Deckung).
     */
    @TestVisible
    public class ReplayResult {
        @TestVisible public Id accountId;
        @TestVisible public Map<Id, Decimal> blockRest = new Map<Id, Decimal>();
        @TestVisible public Decimal accountRest = 0;
        @TestVisible public Date accountNaechstesAblauf;
        @TestVisible public Integer linesCreated = 0;
        @TestVisible public Integer linesDeleted = 0;
    }

    /**
     * Kern: Voll-Replay für einen Kunden. Safe to call repeatedly
     * (idempotent — das Replay ist die einzige Wahrheitsquelle).
     */
    public static ReplayResult recalcAccount(Id accountId) {
        if (accountId == null) {
            return null;
        }
        ReplayResult result = new ReplayResult();
        result.accountId = accountId;

        // 1. Ahnenkette (ParentId — Haus 521: Level-Walk, Zyklus-Guard).
        Map<Id, Id> parentOf = loadAncestors(new Set<Id>{ accountId });
        List<Id> chain = ancestorChain(accountId, parentOf);

        // 2. Blöcke laden: eigene (Ablauf aufsteigend) + erlaubte Ahnen-
        //    Blöcke je Ebene (ab nächstem Vorfahren aufwärts).
        List<Stundenblock__c> blocks = loadConsumableBlocks(chain);
        if (blocks.isEmpty() && countBookings(accountId) == 0) {
            // Nichts zu tun: keine Blöcke, keine Buchungen.
            return result;
        }

        // 3. Gueltige Buchungen (ein Query, Order by Buchungsdatum/CreatedDate).
        //    OwnerId + Faktor__c werden fuer Share-Vergabe bzw.
        //    write-only-on-change-Faktor-Pflege benoetigt.
        List<Zeitbuchung__c> bookings = [
            SELECT Id, Account__c, OwnerId, Case__c, Buchungsdatum__c,
                   Dauer_Stunden__c, Storniert__c, Faktor__c, CreatedDate
            FROM Zeitbuchung__c
            WHERE Account__c = :accountId
              AND Storniert__c = false
            WITH SYSTEM_MODE
            ORDER BY Buchungsdatum__c, CreatedDate
        ];

        // 4. Feiertagsliste (ein Query vor der Schleife — ADR-9).
        Set<Date> holidays = loadHolidays();

        // 5. Replay: In-Memory-Rest je Block, Verbrauchszeilen je Buchung.
        Map<Id, Decimal> rest = new Map<Id, Decimal>();
        for (Stundenblock__c b : blocks) {
            Decimal r = b.Rest_Stunden__c == null ? 0 : b.Rest_Stunden__c;
            // Voll-Replay startet bei Anfangs-Stunden — der gespeicherte
            // Rest ist das Ergebnis DES letzten Replays; für ein korrektes
            // Replay aller Buchungen muss bei ANFANGS neu gerechnet werden.
            rest.put(b.Id, b.Anfangs_Stunden__c == null ? 0 : b.Anfangs_Stunden__c);
        }

        // Zu löschende Alt-Zeilen: alle Replay-Zeilen (Offen) ALLER
        // Buchungen dieses Kunden — auch stornierter (deren Zeilen das
        // Replay nicht neu erzeugt, aber auch nicht behalten darf).
        // Zeilen mit Entscheidung != Offen bleiben (Design ADR-3).
        List<Id> allBookingIds = new List<Id>();
        // Mirror-Map Case__c (SCRUM-551/ADR-5 rev): fuer den Mirror-Sync
        // auf erhaltenen Zeilen auch bei stornierten Buchungen noetig.
        Map<Id, Id> bookingCaseOf = new Map<Id, Id>();
        for (Zeitbuchung__c zb : [
            SELECT Id, Case__c FROM Zeitbuchung__c
            WHERE Account__c = :accountId
            WITH SYSTEM_MODE
        ]) {
            allBookingIds.add(zb.Id);
            bookingCaseOf.put(zb.Id, zb.Case__c);
        }
        List<Stundenverbrauch__c> deleteCandidates = allBookingIds.isEmpty()
            ? new List<Stundenverbrauch__c>()
            : [
                SELECT Id
                FROM Stundenverbrauch__c
                WHERE Zeitbuchung__c IN :allBookingIds
                  AND (Ueberzug_Entscheidung__c = null
                       OR Ueberzug_Entscheidung__c = 'Offen')
                WITH SYSTEM_MODE
              ];

        List<Stundenverbrauch__c> newLines = new List<Stundenverbrauch__c>();
        Date today = Date.today();
        // Faktor-Pflege (write-only-on-change): bookings whose stored
        // Faktor__c differs from the replayed factor get an update.
        List<Zeitbuchung__c> faktorUpdates = new List<Zeitbuchung__c>();

        for (Zeitbuchung__c booking : bookings) {
            Decimal dauer = booking.Dauer_Stunden__c == null ? 0 : booking.Dauer_Stunden__c;
            Decimal faktor = factorFor(booking.Buchungsdatum__c, holidays);
            Decimal storedFaktor = booking.Faktor__c == null
                ? FAKTOR_NORMAL : booking.Faktor__c;
            if (storedFaktor.setScale(2) != faktor.setScale(2)) {
                faktorUpdates.add(new Zeitbuchung__c(
                    Id = booking.Id,
                    Faktor__c = faktor.setScale(2)
                ));
            }
            Decimal remaining = (dauer * faktor).setScale(2);
            Integer seq = 0;
            for (Stundenblock__c block : blocks) {
                if (remaining <= 0) {
                    break;
                }
                // Block nur nutzbar, wenn er am Buchungstag nicht abgelaufen
                // ist und noch Rest hat (Design ADR-3 Schritt 3).
                if (block.Ablaufdatum__c == null
                    || block.Ablaufdatum__c < booking.Buchungsdatum__c) {
                    continue;
                }
                Decimal avail = rest.containsKey(block.Id) ? rest.get(block.Id) : 0;
                if (avail <= 0) {
                    continue;
                }
                Decimal take = Math.min(remaining, avail);
                newLines.add(new Stundenverbrauch__c(
                    Zeitbuchung__c = booking.Id,
                    Stundenblock__c = block.Id,
                    Reihenfolge__c = seq,
                    Zugebuchte_Stunden__c = take.setScale(2),
                    Ist_Ueberzug__c = false,
                    Case__c = booking.Case__c
                ));
                rest.put(block.Id, avail - take);
                remaining = remaining - take;
                seq++;
            }
            if (remaining > 0) {
                // Überzug-Zeile (ADR-5: ungedeckte Zeit ist immer Überzug).
                newLines.add(new Stundenverbrauch__c(
                    Zeitbuchung__c = booking.Id,
                    Reihenfolge__c = seq,
                    Zugebuchte_Stunden__c = remaining.setScale(2),
                    Ist_Ueberzug__c = true,
                    Case__c = booking.Case__c
                ));
            }
        }

        // 6. Entscheidungen Vom_Block_abgezogen anwenden (AC5, Design 2.3):
        //    in LastModifiedDate-Reihenfolge vom nächsten aktiven Block
        //    verrechnet. Die Überzug-Zeile bleibt erhalten (Audit).
        //    Nur Buchungen mit Storniert=false (bookingIds) — eine
        //    stornierte Buchung darf nicht mehr vom Block abziehen.
        List<Id> bookingIds = new List<Id>();
        for (Zeitbuchung__c b : bookings) {
            bookingIds.add(b.Id);
        }
        List<Stundenverbrauch__c> decisions = bookingIds.isEmpty()
            ? new List<Stundenverbrauch__c>()
            : [
                SELECT Id, Zugebuchte_Stunden__c, LastModifiedDate
                FROM Stundenverbrauch__c
                WHERE Zeitbuchung__c IN :bookingIds
                  AND Ueberzug_Entscheidung__c = 'Vom_Block_abgezogen'
                WITH SYSTEM_MODE
                ORDER BY LastModifiedDate
              ];
        for (Stundenverbrauch__c d : decisions) {
            Decimal hours = d.Zugebuchte_Stunden__c == null ? 0 : d.Zugebuchte_Stunden__c;
            // Nächster aktiver Block: frühester Ablauf zuerst, Rest > 0,
            // nicht abgelaufen (heute). Blocks ist bereits in
            // Consumption-Ordnung sortiert.
            for (Stundenblock__c block : blocks) {
                if (hours <= 0) {
                    break;
                }
                if (block.Ablaufdatum__c == null || block.Ablaufdatum__c < today) {
                    continue;
                }
                Decimal avail = rest.containsKey(block.Id) ? rest.get(block.Id) : 0;
                if (avail <= 0) {
                    continue;
                }
                Decimal take = Math.min(hours, avail);
                rest.put(block.Id, avail - take);
                hours = hours - take;
            }
            // Rest > 0 nach allen Blöcken: „keine Nachholung" (Design 2.3) —
            // die Entscheidung war zulässig, als sie getroffen wurde; was
            // heute verrechnet werden kann, wird verrechnet.
        }

        // 7. DML (alles SYSTEM_MODE, Chunks 50):
        //    a) Alt-Zeilen löschen
        engineDeleteActive = true;
        try {
            for (Integer i = 0; i < deleteCandidates.size(); i += DML_CHUNK) {
                Integer endIdx = Math.min(i + DML_CHUNK, deleteCandidates.size());
                List<Stundenverbrauch__c> chunk = new List<Stundenverbrauch__c>();
                for (Integer j = i; j < endIdx; j++) {
                    chunk.add(deleteCandidates.get(j));
                }
                Database.delete(chunk, false, AccessLevel.SYSTEM_MODE);
            }
        } finally {
            engineDeleteActive = false;
        }
        result.linesDeleted = deleteCandidates.size();

        //    b) Neue Zeilen.insert (Master-Detail-Kind, Owner erbt vom
        //       Parent — SYSTEM_MODE umgeht FLS des ausführenden Users).
        for (Integer i = 0; i < newLines.size(); i += DML_CHUNK) {
            Integer endIdx = Math.min(i + DML_CHUNK, newLines.size());
            List<Stundenverbrauch__c> chunk = new List<Stundenverbrauch__c>();
            for (Integer j = i; j < endIdx; j++) {
                chunk.add(newLines.get(j));
            }
            Database.insert(chunk, false, AccessLevel.SYSTEM_MODE);
        }
        result.linesCreated = newLines.size();

        //    b2) Mirror-Sync Case__c auf ERHALTENEN Zeilen (SCRUM-551,
        //        ADR-5 rev): Zeilen mit Entscheidung != null/'Offen'
        //        ueberstehen das Replay; aendert die Buchung ihren Case,
        //        heilt der naechste Recalc den Spiegel — Entscheidungs-
        //        felder bleiben unangetastet.
        List<Stundenverbrauch__c> mirrorSync = allBookingIds.isEmpty()
            ? new List<Stundenverbrauch__c>()
            : [
                SELECT Id, Zeitbuchung__c, Case__c
                FROM Stundenverbrauch__c
                WHERE Zeitbuchung__c IN :allBookingIds
                  AND Ueberzug_Entscheidung__c != null
                  AND Ueberzug_Entscheidung__c != 'Offen'
                WITH SYSTEM_MODE
              ];
        List<Stundenverbrauch__c> mirrorUpdates = new List<Stundenverbrauch__c>();
        for (Stundenverbrauch__c l : mirrorSync) {
            Id target = bookingCaseOf.containsKey(l.Zeitbuchung__c)
                ? bookingCaseOf.get(l.Zeitbuchung__c)
                : null;
            if (l.Case__c != target) {
                mirrorUpdates.add(new Stundenverbrauch__c(
                    Id = l.Id,
                    Case__c = target
                ));
            }
        }
        for (Integer i = 0; i < mirrorUpdates.size(); i += DML_CHUNK) {
            Integer endIdx = Math.min(i + DML_CHUNK, mirrorUpdates.size());
            List<Stundenverbrauch__c> chunk = new List<Stundenverbrauch__c>();
            for (Integer j = i; j < endIdx; j++) {
                chunk.add(mirrorUpdates.get(j));
            }
            Database.update(chunk, false, AccessLevel.SYSTEM_MODE);
        }

        //    c) Block-Rest schreiben (write-only-on-change, Haus 507).
        List<Stundenblock__c> blockUpdates = new List<Stundenblock__c>();
        for (Stundenblock__c b : blocks) {
            Decimal newRest = rest.containsKey(b.Id) ? rest.get(b.Id) : 0;
            Decimal oldRest = b.Rest_Stunden__c == null ? 0 : b.Rest_Stunden__c;
            if (oldRest.setScale(2) != newRest.setScale(2)) {
                blockUpdates.add(new Stundenblock__c(
                    Id = b.Id,
                    Rest_Stunden__c = newRest.setScale(2)
                ));
            }
        }
        for (Integer i = 0; i < blockUpdates.size(); i += DML_CHUNK) {
            Integer endIdx = Math.min(i + DML_CHUNK, blockUpdates.size());
            List<Stundenblock__c> chunk = new List<Stundenblock__c>();
            for (Integer j = i; j < endIdx; j++) {
                chunk.add(blockUpdates.get(j));
            }
            Database.update(chunk, false, AccessLevel.SYSTEM_MODE);
        }
        for (Stundenblock__c b : blocks) {
            result.blockRest.put(b.Id, rest.containsKey(b.Id) ? rest.get(b.Id) : 0);
        }

        //    c2) Faktor__c-Pflege (write-only-on-change; U1/AC3 — das
        //        Feld ist im UI sichtbar, damit der 1.5-Faktor nachvoll-
        //        ziehbar ist). Die Update-DML feuert den Zeitbuchung-
        //        Trigger, dessen Enqueue-Logik aber nur auf relevante
        //        Felder reagiert (Faktor__c ist NICHT relevant) — kein
        //        Reflex-Recalc.
        for (Integer i = 0; i < faktorUpdates.size(); i += DML_CHUNK) {
            Integer endIdx = Math.min(i + DML_CHUNK, faktorUpdates.size());
            List<Zeitbuchung__c> chunk = new List<Zeitbuchung__c>();
            for (Integer j = i; j < endIdx; j++) {
                chunk.add(faktorUpdates.get(j));
            }
            Database.update(chunk, false, AccessLevel.SYSTEM_MODE);
        }

        //    c3) Agent-Read-Shares auf verbrauchierte Blocks (Design
        //        § 2.1/ADR-7: "Agent: Read-Share auf die Blocke seines
        //        gebuchten Kunden" — § 4.4 existiert im Design-Doc nicht
        //        (Design-Luecke, im Handoff benennt); Vergabe hier im
        //        Engine-Pfad beim Verbrauch, Duplicate-Guard ueber
        //        Share-Query (ein Query, Haus-Muster CommissionStatement
        //        Service.injectLineManagerShares).
        grantAgentReadShares(bookings, blocks, newLines);

        //    d) Account-Summenfelder (AC8): Rest = Summe der nicht
        //       abgelaufenen Blöcke; nächstes Ablauf = frühestes
        //       Ablaufdatum mit Rest > 0, nicht abgelaufen.
        Decimal accountRest = 0;
        Date nextExpiry = null;
        for (Stundenblock__c b : blocks) {
            Decimal r = rest.containsKey(b.Id) ? rest.get(b.Id) : 0;
            Boolean expired = b.Ablaufdatum__c != null && b.Ablaufdatum__c < today;
            if (!expired && r > 0) {
                accountRest += r;
                if (nextExpiry == null || b.Ablaufdatum__c < nextExpiry) {
                    nextExpiry = b.Ablaufdatum__c;
                }
            }
        }
        Account acc = [
            SELECT Id, Kontingent_Reststunden__c, Kontingent_Naechstes_Ablauf__c
            FROM Account WHERE Id = :accountId WITH SYSTEM_MODE
        ];
        Account upd = new Account(Id = acc.Id);
        Boolean accDirty = false;
        Decimal oldAccRest = acc.Kontingent_Reststunden__c == null ? 0 : acc.Kontingent_Reststunden__c;
        if (oldAccRest.setScale(2) != accountRest.setScale(2)) {
            upd.Kontingent_Reststunden__c = accountRest.setScale(2);
            accDirty = true;
        }
        if (acc.Kontingent_Naechstes_Ablauf__c != nextExpiry) {
            upd.Kontingent_Naechstes_Ablauf__c = nextExpiry;
            accDirty = true;
        }
        if (accDirty) {
            Database.update(new List<Account>{ upd }, false, AccessLevel.SYSTEM_MODE);
        }
        result.accountRest = accountRest.setScale(2);
        result.accountNaechstesAblauf = nextExpiry;
        return result;
    }

    /**
     * recalcMany: Dedupe + ein Queueable pro Aufruf (Kette wie
     * GroupRollupEnqueuer/Job, Haus 521).
     */
    public static void recalcMany(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }
        Set<Id> deduped = new Set<Id>();
        for (Id id : accountIds) {
            if (id != null) {
                deduped.add(id);
            }
        }
        if (deduped.isEmpty()) {
            return;
        }
        KontingentRecalcJob.enqueue(deduped);
    }

    // ---------------------------------------------------------------- steps

    /**
     * Faktor je Buchungsdatum (U1: Sa/So/Feiertag -> 1.5).
     * Wochenend-Erkennung ohne platform-dayOfWeek (Apex' Date hat KEINE
     * dayOfWeek()/format() — org-verifiziert 2026-12-22; Haus-Muster
     * CaseReminderService.isWorkingDay): EPOCH_ANCHOR 1970-01-01 =
     * Donnerstag. w = Math.mod(daysBetween, 7): 0=Do 1=Fr 2=Sa 3=So
     * 4=Mo 5=Di 6=Mi. Wochenende = w in {2,3}.
     */
    public static Decimal factorFor(Date bookingDate, Set<Date> holidays) {
        if (bookingDate == null) {
            return FAKTOR_NORMAL;
        }
        Long off = EPOCH_ANCHOR.daysBetween(bookingDate);
        Long w = Math.mod(off, 7);
        Boolean weekend = (w == 2 || w == 3);
        if (weekend || (holidays != null && holidays.contains(bookingDate))) {
            return FAKTOR_ERHOEHT;
        }
        return FAKTOR_NORMAL;
    }

    /** Verifizierter Anker: 1970-01-01 (UTC-Mitternacht), ein Donnerstag. */
    private static final Date EPOCH_ANCHOR = Date.valueOf('1970-01-01');

    /**
     * Agent-Read-Shares auf die Blocks, deren Stunden die Buchung des
     * jeweiligen Agents verbraucht hat (Design § 2.1: "Agent: Read-Share
     * auf die Blocks seines gebuchten Kunden"; § 4.4 fehlt im Design-Doc
     * — Vergabe hier im Engine-Pfad, im Handoff benannt).
     *
     * Duplicate-Guard: EIN Share-Query ueber alle Parent-Ids vor der
     * Schleife; bereits vorhandene (ParentId, UserOrGroupId)-Paare werden
     * nicht erneut eingefuegt. Insert SYSTEM_MODE, RowCause 'Manual'
     * (Haus-Muster CommissionStatementService.injectLineManagerShares).
     * Shares auf Eltern-Blocks mit Konzern_Erlaubnis gehen an den
     * buchenden Agent (er consumer sie ueber die Buchung).
     */
    private static void grantAgentReadShares(
        List<Zeitbuchung__c> bookings,
        List<Stundenblock__c> blocks,
        List<Stundenverbrauch__c> newLines) {
        if (newLines.isEmpty() || bookings.isEmpty()) {
            return;
        }
        Map<Id, Id> bookingToOwner = new Map<Id, Id>();
        for (Zeitbuchung__c b : bookings) {
            if (b.OwnerId != null) {
                bookingToOwner.put(b.Id, b.OwnerId);
            }
        }
        if (bookingToOwner.isEmpty()) {
            return;
        }
        // Gewuemschte Paare: (blockId, agentUserId) aus den Nicht-
        // Ueberzug-Zeilen (Ueberzug-Zeilen haben keinen Block).
        Set<Id> wantedBlockIds = new Set<Id>();
        Set<Id> wantedUserIds = new Set<Id>();
        Set<String> wantedPairs = new Set<String>();
        for (Stundenverbrauch__c l : newLines) {
            if (l.Stundenblock__c == null || l.Ist_Ueberzug__c) {
                continue;
            }
            Id owner = bookingToOwner.get(l.Zeitbuchung__c);
            if (owner == null) {
                continue;
            }
            wantedBlockIds.add(l.Stundenblock__c);
            wantedUserIds.add(owner);
            wantedPairs.add(l.Stundenblock__c + '|' + owner);
        }
        if (wantedPairs.isEmpty()) {
            return;
        }
        // Duplicate-Guard: ein Query ueber alle relevanten Shares.
        Set<String> existingPairs = new Set<String>();
        for (Stundenblock__Share s : [
            SELECT ParentId, UserOrGroupId
            FROM Stundenblock__Share
            WHERE ParentId IN :wantedBlockIds
              AND UserOrGroupId IN :wantedUserIds
            WITH SYSTEM_MODE
        ]) {
            existingPairs.add(s.ParentId + '|' + s.UserOrGroupId);
        }
        List<Stundenblock__Share> toInsert = new List<Stundenblock__Share>();
        for (String pair : wantedPairs) {
            if (existingPairs.contains(pair)) {
                continue;
            }
            Integer sep = pair.indexOf('|');
            toInsert.add(new Stundenblock__Share(
                ParentId = pair.substring(0, sep),
                UserOrGroupId = pair.substring(sep + 1),
                AccessLevel = 'Read',
                RowCause = 'Manual'
            ));
        }
        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, false, AccessLevel.SYSTEM_MODE);
        }
    }

    /** Feiertagsliste — ein Query (ADR-9: kein SOQL in Schleifen). */
    private static Set<Date> loadHolidays() {
        Set<Date> holidays = new Set<Date>();
        for (Feiertag__c f : [SELECT Datum__c FROM Feiertag__c WITH SYSTEM_MODE]) {
            if (f.Datum__c != null) {
                holidays.add(f.Datum__c);
            }
        }
        return holidays;
    }

    private static Integer countBookings(Id accountId) {
        return [SELECT COUNT() FROM Zeitbuchung__c
                WHERE Account__c = :accountId WITH SYSTEM_MODE];
    }

    /**
     * Consumptions-fähige Blöcke in Verbrauchs-Reihenfolge (ADR-4):
     * eigene Blöcke (Ablauf aufsteigend), dann je Ahnen-Ebene (nächster
     * Vorfahren zuerst) die Blöcke mit Konzern_Erlaubnis__c=true
     * (Ablauf aufsteigend).
     */
    private static List<Stundenblock__c> loadConsumableBlocks(List<Id> chain) {
        // chain[0] = der Kunde selbst, chain[1..] = Vorfahren aufwärts.
        List<Stundenblock__c> own = [
            SELECT Id, Account__c, Anfangs_Stunden__c, Rest_Stunden__c,
                   Ablaufdatum__c, Konzern_Erlaubnis__c
            FROM Stundenblock__c
            WHERE Account__c = :chain[0]
            WITH SYSTEM_MODE
            ORDER BY Ablaufdatum__c
        ];
        List<List<Stundenblock__c>> ordered = new List<List<Stundenblock__c>>();
        ordered.add(own);
        if (chain.size() > 1) {
            List<Id> ancestorIds = new List<Id>();
            for (Integer j = 1; j < chain.size(); j++) {
                ancestorIds.add(chain.get(j));
            }
            for (Stundenblock__c b : [
                SELECT Id, Account__c, Anfangs_Stunden__c, Rest_Stunden__c,
                       Ablaufdatum__c, Konzern_Erlaubnis__c
                FROM Stundenblock__c
                WHERE Account__c IN :ancestorIds
                  AND Konzern_Erlaubnis__c = true
                WITH SYSTEM_MODE
                ORDER BY Ablaufdatum__c
            ]) {
                // Level-Zuordnung: je nach Ebene sortieren.
                Integer level = ancestorIds.indexOf(b.Account__c) + 1;
                while (ordered.size() <= level) {
                    ordered.add(new List<Stundenblock__c>());
                }
                ordered.get(level).add(b);
            }
        }
        List<Stundenblock__c> result = new List<Stundenblock__c>();
        for (List<Stundenblock__c> level : ordered) {
            result.addAll(level);
        }
        return result;
    }

    /**
     * Ahnenkette über ParentId (Haus 521 loadAncestors: Level-Walk mit
     * IN-Bind, ein Query pro Ebene, Zyklus-Guard via Depth-Cap).
     * Gibt die Kette [Kunde, Eltern, Grandparent, ...] zurück.
     */
    private static Map<Id, Id> loadAncestors(Set<Id> startIds) {
        Map<Id, Id> parentOf = new Map<Id, Id>();
        Set<Id> toResolve = new Set<Id>();
        for (Account a : [SELECT Id, ParentId FROM Account
                          WHERE Id IN :startIds
                          WITH SYSTEM_MODE]) {
            if (a.ParentId != null) {
                parentOf.put(a.Id, a.ParentId);
                toResolve.add(a.ParentId);
            }
        }
        Integer depth = 0;
        while (!toResolve.isEmpty() && depth < DEPTH_CAP) {
            Set<Id> unknown = new Set<Id>();
            for (Id pid : toResolve) {
                if (!parentOf.containsKey(pid)) {
                    unknown.add(pid);
                }
            }
            toResolve.clear();
            if (unknown.isEmpty()) {
                break;
            }
            for (Account p : [SELECT Id, ParentId FROM Account
                              WHERE Id IN :unknown
                              WITH SYSTEM_MODE]) {
                parentOf.put(p.Id, p.ParentId);
                if (p.ParentId != null) {
                    toResolve.add(p.ParentId);
                }
            }
            depth++;
        }
        return parentOf;
    }

    /** chain[0]=accountId, dann aufwärts; Zyklus-Schutz via visited. */
    private static List<Id> ancestorChain(Id accountId, Map<Id, Id> parentOf) {
        List<Id> chain = new List<Id>{ accountId };
        Set<Id> visited = new Set<Id>{ accountId };
        Id cur = accountId;
        Integer depth = 0;
        while (depth < DEPTH_CAP) {
            Id p = parentOf.containsKey(cur) ? parentOf.get(cur) : null;
            if (p == null || !visited.add(p)) {
                break;
            }
            chain.add(p);
            cur = p;
            depth++;
        }
        return chain;
    }
}