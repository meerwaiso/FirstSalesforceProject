/**
 * [SCRUM-550] MonatsabschlussHandler — Normalisierung, Duplikat-Guard
 * und Close-Snapshot (Design § 2.6).
 *
 * Snapshot-Semantik (gerechnet im Close-Moment, alle Queries/Writes
 * SYSTEM_MODE — Snapshot-Felder sind Engine-Space):
 *  - Gekauft   = Summe Anfangs_Stunden__c der Blocks mit CreatedDate im
 *                Monat OHNE Aus_Altdaten_Import__c (Migrationsblocks
 *                sind keine Neukaufe des Monats).
 *  - Verbraucht = Summe Zugebuchte_Stunden__c aller Nicht-Ueberzug-
 *                Zeilen, deren Buchung (Storniert=false) im Monat bucht.
 *  - Verfallen = Summe Rest_Stunden__c der Blocks, deren Ablaufdatum__c
 *                in den Monat faellt.
 *  - Ueberzug  = Summe Zugebuchte_Stunden__c der Ueberzug-Zeilen mit
 *                Buchung im Monat.
 *  - Rest      = Account.Kontingent_Reststunden__c am Close-Tag.
 *
 * @author developer-agent
 * @date 2026-12-22
 */
public without sharing class MonatsabschlussHandler {

    /**
     * before insert: Monat auf den ersten Tag normalisieren +
     * Duplikat-Guard (ein Close je Account+Monat, addError).
     */
    public static void normalizeAndGuard(List<Monatsabschluss__c> newClosings) {
        // Normalisierung (in-place, vor dem Guard).
        Set<Id> accountIds = new Set<Id>();
        Set<Date> months = new Set<Date>();
        for (Monatsabschluss__c c : newClosings) {
            if (c.Monat__c != null) {
                c.Monat__c = ZeitbuchungHandler.firstOfMonth(c.Monat__c);
            }
            if (c.Account__c != null && c.Monat__c != null) {
                accountIds.add(c.Account__c);
                months.add(c.Monat__c);
            }
        }
        // Duplikat-Guard: bestehende Closings + Duplikate IMSELBEN
        // Trigger-Lauf (zwei neue Records mit gleichem Account+Monat
        // im selben Insert).
        Set<String> seen = new Set<String>();
        if (!accountIds.isEmpty() && !months.isEmpty()) {
            for (Monatsabschluss__c existing : [
                SELECT Account__c, Monat__c
                FROM Monatsabschluss__c
                WHERE Account__c IN :accountIds
                  AND Monat__c IN :months
                WITH SYSTEM_MODE
            ]) {
                seen.add(existing.Account__c + '|' + existing.Monat__c);
            }
        }
        for (Monatsabschluss__c c : newClosings) {
            if (c.Account__c == null || c.Monat__c == null) {
                continue; // Pflicht kommt aus dem Feld-Metadatum (required)
            }
            String key = c.Account__c + '|' + c.Monat__c;
            if (seen.contains(key)) {
                c.addError('Fuer diesen Monat existiert bereits ein '
                    + 'Monatsabschluss (ein Close je Kunde und Monat).');
            } else {
                seen.add(key);
            }
        }
    }

    /** after insert: Snapshot via Queueable (ein Job fuer alle Closings). */
    public static void enqueueSnapshot(List<Monatsabschluss__c> newClosings) {
        List<Id> closingIds = new List<Id>();
        for (Monatsabschluss__c c : newClosings) {
            closingIds.add(c.Id);
        }
        if (closingIds.isEmpty()) {
            return;
        }
        System.enqueueJob(new KontingentCloseJob(closingIds));
    }

    // ---------------------------------------------------------------- Snapshot

    /**
     * Snapshot fuer EIN Closing — von KontingentCloseJob aufgerufen
     * (async, SYSTEM_MODE). Public fuer Tests.
     */
    public static void snapshot(Monatsabschluss__c closing) {
        if (closing == null || closing.Account__c == null
            || closing.Monat__c == null) {
            return;
        }
        Date monthStart = closing.Monat__c;
        Date monthEnd = monthStart.addMonths(1); // exclusive

        Decimal bought = 0;
        Decimal consumed = 0;
        Decimal expired = 0;
        Decimal carried = 0;

        // Gekauft + Verfallen: je EIN Block-Query ueber den Account
        // (CreatedDate-/Ablaufdatum-Fenster in-memory — Blocks pro Kunde
        // sind eine kleine Zahl, kein Grund fuer zwei SOQLs).
        List<Stundenblock__c> blocks = [
            SELECT Anfangs_Stunden__c, Rest_Stunden__c, Ablaufdatum__c,
                   CreatedDate, Aus_Altdaten_Import__c
            FROM Stundenblock__c
            WHERE Account__c = :closing.Account__c
            WITH SYSTEM_MODE
        ];
        for (Stundenblock__c b : blocks) {
            Boolean createdInMonth = b.CreatedDate != null
                && b.CreatedDate.date() >= monthStart
                && b.CreatedDate.date() < monthEnd;
            if (createdInMonth && !b.Aus_Altdaten_Import__c) {
                bought += b.Anfangs_Stunden__c == null ? 0 : b.Anfangs_Stunden__c;
            }
            Boolean expiresInMonth = b.Ablaufdatum__c != null
                && b.Ablaufdatum__c >= monthStart
                && b.Ablaufdatum__c < monthEnd;
            if (expiresInMonth) {
                expired += b.Rest_Stunden__c == null ? 0 : b.Rest_Stunden__c;
            }
        }

        // Verbraucht + Ueberzug: Buchungen des Monats (ein Query), dann
        // deren Zeilen (ein Query) — kein SOQL in Schleifen.
        List<Id> bookingIds = new List<Id>();
        for (Zeitbuchung__c zb : [
            SELECT Id FROM Zeitbuchung__c
            WHERE Account__c = :closing.Account__c
              AND Storniert__c = false
              AND Buchungsdatum__c >= :monthStart
              AND Buchungsdatum__c < :monthEnd
            WITH SYSTEM_MODE
        ]) {
            bookingIds.add(zb.Id);
        }
        if (!bookingIds.isEmpty()) {
            for (Stundenverbrauch__c l : [
                SELECT Ist_Ueberzug__c, Zugebuchte_Stunden__c
                FROM Stundenverbrauch__c
                WHERE Zeitbuchung__c IN :bookingIds
                WITH SYSTEM_MODE
            ]) {
                Decimal hours = l.Zugebuchte_Stunden__c == null
                    ? 0 : l.Zugebuchte_Stunden__c;
                if (l.Ist_Ueberzug__c) {
                    carried += hours;
                } else {
                    consumed += hours;
                }
            }
        }

        // Rest: Account-Kontingent-Reststunden am Close-Tag.
        Decimal accountRest = 0;
        for (Account a : [
            SELECT Kontingent_Reststunden__c FROM Account
            WHERE Id = :closing.Account__c WITH SYSTEM_MODE
        ]) {
            accountRest = a.Kontingent_Reststunden__c == null
                ? 0 : a.Kontingent_Reststunden__c;
        }

        Monatsabschluss__c upd = new Monatsabschluss__c(
            Id = closing.Id,
            Gekaufte_Stunden__c = bought.setScale(2),
            Verbrauchte_Stunden__c = consumed.setScale(2),
            Verfallene_Stunden__c = expired.setScale(2),
            Ueberzug_Stunden__c = carried.setScale(2),
            Rest_Stunden__c = accountRest.setScale(2)
        );
        Database.update(new List<Monatsabschluss__c>{ upd },
            false, AccessLevel.SYSTEM_MODE);
    }
}