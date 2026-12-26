/**
 * [SCRUM-566] Bestandsservice: Bewegungen werden NUR hier angewandt (AK2).
 *
 * Pessimistic Locking: SELECT ... FOR UPDATE auf die betroffenen Lagerbestand-Zeilen
 * serialisiert gleichzeitige Buchungen auf dieselbe Zeile (Row-Locks) — Never-below-zero
 * gilt auch bei parallelen Buchungen. Lock-Reihenfolge: Von-Zeile vor Nach-Zeile,
 * sortiert nach Lagerbestand.Id (Deadlock-Minimierung, Design §Governor).
 *
 * Direkt-Edit von Lagerbestand__c.Menge__c wird vom LagerbestandTrigger abgelehnt
 * (addError), ausgenommen System-Schreibpfade dieses Service (static Flag).
 *
 * @author developer-agent
 * @date 2026-12-26
 */
public without sharing class LagerBestandService {

    /** Vom LagerbestandTrigger ausgewertet: System-Schreibpfade duerfen Menge__c aendern. */
    public static Boolean suppressDirectEditGuard = false;

    public class BestandException extends Exception {}

    /**
     * Van-Grenze (Anwendungslogik, kein Sharing — PO-Kommentar): True wenn der
     * agierende User NUR das Techniker-PS hat (weder Lager noch Disposition noch
     * Serviceleitung). fuer Buchungs-Checks in Lagerbewegung/Verbrauch/Reservierung.
     */
    public static Boolean istNurTechniker() {
        Set<String> ps = new Set<String>();
        for (PermissionSetAssignment a : [
                SELECT PermissionSet.Name FROM PermissionSetAssignment
                WHERE AssigneeId = :UserInfo.getUserId()
                  AND PermissionSet.Name LIKE 'SCRUM566%']) {
            ps.add(a.PermissionSet.Name);
        }
        return ps.contains('SCRUM566_Techniker')
            && !ps.contains('SCRUM566_Lager')
            && !ps.contains('SCRUM566_Disposition')
            && !ps.contains('SCRUM566_Serviceleitung');
    }

    /**
     * Wendet eine frische Lagerbewegung an.
     * Richtung: Menge verlaesst Bestand_Von__c (wenn gesetzt) und geht nach
     * Bestand_Nach__c (wenn gesetzt); Warenannahme hat nur Nach, Verbrauch nur Von.
     * Wirft BestandException (Rollback der gesamten Transaktion), wenn eine Zeile
     * unter null fallen wuerde — die Bewegung entsteht dann nicht (AK2).
     */
    public static void applyMovement(Lagerbewegung__c bewegung) {
        if (bewegung.Bestand_Von__c == null && bewegung.Bestand_Nach__c == null) {
            throw new BestandException('Lagerbewegung braucht Bestand_Von__c oder Bestand_Nach__c.');
        }
        Set<Id> ids = new Set<Id>();
        if (bewegung.Bestand_Von__c != null) ids.add(bewegung.Bestand_Von__c);
        if (bewegung.Bestand_Nach__c != null) ids.add(bewegung.Bestand_Nach__c);

        // Lock-Reihenfolge deterministisch (Id-Aufzaehlung ist unstabil).
        List<Id> sorted = new List<Id>(ids);
        sorted.sort();

        List<Lagerbestand__c> rows = new List<Lagerbestand__c>();
        suppressDirectEditGuard = true;
        try {
            rows = [SELECT Id, Menge__c, Ersatzteil__c, Lagerort_Typ__c, Techniker__c
                    FROM Lagerbestand__c WHERE Id IN :sorted FOR UPDATE];
        } finally {
            suppressDirectEditGuard = false;
        }

        Map<Id, Lagerbestand__c> byId = new Map<Id, Lagerbestand__c>(rows);
        Decimal menge = bewegung.Menge__c;

        if (bewegung.Bestand_Von__c != null) {
            Lagerbestand__c von = byId.get(bewegung.Bestand_Von__c);
            if (von == null) {
                throw new BestandException('Quell-Bestand ' + bewegung.Bestand_Von__c + ' nicht gefunden.');
            }
            if (von.Menge__c - menge < 0) {
                throw new BestandException('Bestand ' + von.Id + ' darf nicht unter null fallen (Menge '
                    + von.Menge__c + ', Bewegung ' + menge + ').');
            }
            von.Menge__c -= menge;
        }
        if (bewegung.Bestand_Nach__c != null) {
            Lagerbestand__c nach = byId.get(bewegung.Bestand_Nach__c);
            if (nach == null) {
                throw new BestandException('Ziel-Bestand ' + bewegung.Bestand_Nach__c + ' nicht gefunden.');
            }
            nach.Menge__c += menge;
        }

        suppressDirectEditGuard = true;
        try {
            update rows;
        } finally {
            suppressDirectEditGuard = false;
        }
    }

    /**
     * AK7 Mindestmenge: fuer jede betroffene ZL-Zeile pruefen — frei < Mindestmenge und
     * Flag false -> Meldung ans Lager + Flag true. Auffuellung (frei >= Mindestmenge) -> Flag false.
     * Gibt die zu versendenden Meldungstexte zurueck (Versand macht der Trigger/Caller).
     */
    public static List<String> checkMindestmeldung(Set<Id> ersatzteilIds) {
        List<String> meldungen = new List<String>();
        Map<Id, Ersatzteil__c> teile = new Map<Id, Ersatzteil__c>([
            SELECT Id, Name, Nummer__c, Mindestmenge__c, Mindestmeldung_Ausgeloest__c
            FROM Ersatzteil__c WHERE Id IN :ersatzteilIds]);
        List<Lagerbestand__c> zlRows = [
            SELECT Id, Ersatzteil__c, Menge__c, Reserviert__c
            FROM Lagerbestand__c
            WHERE Lagerort_Typ__c = 'Zentrallager' AND Ersatzteil__c IN :ersatzteilIds];
        List<Ersatzteil__c> zuAktualisieren = new List<Ersatzteil__c>();
        Map<Id, Lagerbestand__c> zlByTeil = new Map<Id, Lagerbestand__c>();
        for (Lagerbestand__c r : zlRows) zlByTeil.put(r.Ersatzteil__c, r);

        for (Id teilId : teile.keySet()) {
            Ersatzteil__c teil = teile.get(teilId);
            Lagerbestand__c zl = zlByTeil.get(teilId);
            if (zl == null || teil.Mindestmenge__c == null) continue;
            // Null-sicher: Reserviert__c hat keinen DefaultValue (gemessen Feld-Meta),
            // Mindestmeldung_Ausgeloest__c kann null sein -> Unboxing-NPE (Run 1, Zeile 121).
            Decimal reserviert = zl.Reserviert__c == null ? 0 : zl.Reserviert__c;
            Decimal frei = (zl.Menge__c == null ? 0 : zl.Menge__c) - reserviert;
            Boolean gemeldet = teil.Mindestmeldung_Ausgeloest__c == true;
            if (frei < teil.Mindestmenge__c) {
                if (!gemeldet) {
                    teil.Mindestmeldung_Ausgeloest__c = true;
                    zuAktualisieren.add(teil);
                    meldungen.add(ErsatzteilNotify.bodyMindestmenge(teil.Nummer__c, frei, teil.Mindestmenge__c));
                }
            } else if (gemeldet) {
                // Auffuellung: Flag zuruecksetzen, damit erneutes Unterschreiten erneut meldet.
                teil.Mindestmeldung_Ausgeloest__c = false;
                zuAktualisieren.add(teil);
            }
        }
        if (!zuAktualisieren.isEmpty()) {
            suppressDirectEditGuard = true;
            try {
                update zuAktualisieren;
            } finally {
                suppressDirectEditGuard = false;
            }
        }
        return meldungen;
    }

    /**
     * Rollup Ersatzteil__c.Letzte_Bewegung__c = max(CreatedDate) der Bewegungen des Teils.
     * Laeuft nach dem Insert der Bewegung (Trigger), damit der Rollup den aktuellen Stand sieht.
     */
    public static void rollupLetzteBewegung(Set<Id> ersatzteilIds) {
        List<Ersatzteil__c> teile = [SELECT Id, Letzte_Bewegung__c FROM Ersatzteil__c WHERE Id IN :ersatzteilIds];
        Map<Id, Date> maxDatum = new Map<Id, Date>();
        for (Lagerbewegung__c b : [SELECT Ersatzteil__c, CreatedDate FROM Lagerbewegung__c
                                   WHERE Ersatzteil__c IN :ersatzteilIds]) {
            Date d = Date.valueOf(b.CreatedDate);
            Date best = maxDatum.get(b.Ersatzteil__c);
            if (best == null || d > best) maxDatum.put(b.Ersatzteil__c, d);
        }
        List<Ersatzteil__c> zuAktualisieren = new List<Ersatzteil__c>();
        for (Ersatzteil__c t : teile) {
            Date neu = maxDatum.get(t.Id);
            if (neu != null && (t.Letzte_Bewegung__c == null || neu > t.Letzte_Bewegung__c)) {
                t.Letzte_Bewegung__c = neu;
                zuAktualisieren.add(t);
            }
        }
        if (!zuAktualisieren.isEmpty()) update zuAktualisieren;
    }
}
