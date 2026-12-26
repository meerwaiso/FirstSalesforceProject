/**
 * [SCRUM-566] Reservierungsservice (AK3/AK4): Rollup Reserviert__c, Unterdeckt-Kennzeichnung,
 * Absage-Aufloesung, Warenannahme-Allokierung (Dringlich zuerst, dann nächster Termin),
 * Umbuchungs-Hinweis, Einsatzabschluss-Auflösung.
 *
 * @author developer-agent
 * @date 2026-12-26
 */
public without sharing class ReservierungsService {

    public static final String PS_DISPOSITION = 'SCRUM566_Disposition';
    public static final String PS_LAGER = 'SCRUM566_Lager';

    /**
     * Nach Insert/Update von Reservierung__c: Reserviert__c-Rollup der ZL-Zeile je Teil
     * neu berechnen (Summe Aktiv+Bedient? — nur Aktiv zählt als Reservierung; Bedient ist
     * physisch gedeckt und zählt NICHT mehr in die freie-Menge-Blockade) und
     * Unterdeckt__c der neuen/aktiven Zeile setzen.
     *
     * Design-Entscheidung (im Ticket notiert): Rollup = SUM(Menge) WHERE Status='Aktiv'.
     * 'Bedient' bedeutet gedeckt durch Warenannahme -> darf die freie Menge nicht mehr
     * blockieren, sonst wäre die Allokierung wirkungslos.
     */
    public static void recomputeReserviert(Set<Id> ersatzteilIds) {
        if (ersatzteilIds == null || ersatzteilIds.isEmpty()) return;
        Map<Id, Decimal> sumAktiv = new Map<Id, Decimal>();
        for (AggregateResult ar : [
                SELECT Ersatzteil__c, SUM(Menge__c) s
                FROM Reservierung__c
                WHERE Ersatzteil__c IN :ersatzteilIds AND Status__c = 'Aktiv'
                GROUP BY Ersatzteil__c]) {
            sumAktiv.put((Id) ar.get('Ersatzteil__c'), (Decimal) ar.get('s'));
        }
        List<Lagerbestand__c> zlRows = [
            SELECT Id, Ersatzteil__c, Reserviert__c
            FROM Lagerbestand__c
            WHERE Lagerort_Typ__c = 'Zentrallager' AND Ersatzteil__c IN :ersatzteilIds];
        List<Lagerbestand__c> zuAendern = new List<Lagerbestand__c>();
        for (Lagerbestand__c r : zlRows) {
            Decimal neu = sumAktiv.containsKey(r.Ersatzteil__c) ? sumAktiv.get(r.Ersatzteil__c) : 0;
            if (r.Reserviert__c != neu) {
                r.Reserviert__c = neu;
                zuAendern.add(r);
            }
        }
        if (!zuAendern.isEmpty()) {
            LagerBestandService.suppressDirectEditGuard = true;
            try {
                update zuAendern;
            } finally {
                LagerBestandService.suppressDirectEditGuard = false;
            }
        }
    }

    /**
     * Bei Anlage einer Reservierung: Unterdeckt__c setzen (freie Menge vor Reservierung < Menge)
     * und Einsatz-Flag Teile_Vollstaendig__c = false wenn unterdeckt.
     * Gibt Meldungstexte für den Disponenten zurück (leer wenn alles gedeckt).
     */
    public static List<String> prepareNewReservierungen(List<Reservierung__c> neue) {
        Set<Id> teilIds = new Set<Id>();
        for (Reservierung__c r : neue) teilIds.add(r.Ersatzteil__c);
        Map<Id, Lagerbestand__c> zlByTeil = new Map<Id, Lagerbestand__c>();
        for (Lagerbestand__c z : [SELECT Id, Ersatzteil__c, Menge__c, Reserviert__c
                                  FROM Lagerbestand__c
                                  WHERE Lagerort_Typ__c = 'Zentrallager' AND Ersatzteil__c IN :teilIds]) {
            zlByTeil.put(z.Ersatzteil__c, z);
        }
        Map<Id, String> teilNamen = new Map<Id, String>();
        for (Ersatzteil__c t : [SELECT Id, Nummer__c FROM Ersatzteil__c WHERE Id IN :teilIds]) {
            teilNamen.put(t.Id, t.Nummer__c);
        }
        List<String> meldungen = new List<String>();
        Map<Id, Einsatz__c> einsaetze = new Map<Id, Einsatz__c>();
        Set<Id> einsatzIds = new Set<Id>();
        for (Reservierung__c r : neue) einsatzIds.add(r.Einsatz__c);
        for (Einsatz__c e : [SELECT Id, Name FROM Einsatz__c WHERE Id IN :einsatzIds]) {
            einsaetze.put(e.Id, e);
        }
        Map<Id, List<String>> fehlendJeEinsatz = new Map<Id, List<String>>();
        // Batch-Akkumulation: mehrere Reservierungen desselben Teils im selben
        // Transaktionszug consumption die freie Menge nacheinander (sonst sieht
        // die zweite Zeile den ersten Batch-Teil nicht).
        Map<Id, Decimal> batchReserviert = new Map<Id, Decimal>();
        for (Reservierung__c r : neue) {
            Lagerbestand__c zl = zlByTeil.get(r.Ersatzteil__c);
            // Null-sicher (Reserviert__c kann fuer Alt-Zaetze null sein — Run 1 NPE):
            Decimal frei = (zl == null ? 0 : ((zl.Menge__c == null ? 0 : zl.Menge__c)
                - (zl.Reserviert__c == null ? 0 : zl.Reserviert__c)))
                - (batchReserviert.containsKey(r.Ersatzteil__c) ? batchReserviert.get(r.Ersatzteil__c) : 0);
            batchReserviert.put(r.Ersatzteil__c,
                (batchReserviert.containsKey(r.Ersatzteil__c) ? batchReserviert.get(r.Ersatzteil__c) : 0) + r.Menge__c);
            if (frei < r.Menge__c) {
                r.Unterdeckt__c = true;
                List<String> liste = fehlendJeEinsatz.get(r.Einsatz__c);
                if (liste == null) { liste = new List<String>(); fehlendJeEinsatz.put(r.Einsatz__c, liste); }
                liste.add(teilNamen.containsKey(r.Ersatzteil__c) ? teilNamen.get(r.Ersatzteil__c)
                                                                 : String.valueOf(r.Ersatzteil__c));
            } else {
                r.Unterdeckt__c = false;
            }
        }
        for (Id eid : fehlendJeEinsatz.keySet()) {
            Einsatz__c e = einsaetze.get(eid);
            if (e != null) {
                meldungen.add(ErsatzteilNotify.bodyUnterdeckteReservierung(e.Name, fehlendJeEinsatz.get(eid)));
            }
        }
        return meldungen;
    }

    /**
     * AK3 Absage: alle Aktiv-Reservierungen des Einsatzes -> Storniert (sofort frei).
     * Einsatz-Flag Teile_Vollstaendig__c zurücksetzen ist nicht nötig (Einsatz ist ab).
     */
    public static List<Reservierung__c> storniereForEinsatz(Id einsatzId) {
        List<Reservierung__c> aktiv = [
            SELECT Id, Ersatzteil__c, Status__c FROM Reservierung__c
            WHERE Einsatz__c = :einsatzId AND Status__c = 'Aktiv'];
        for (Reservierung__c r : aktiv) r.Status__c = 'Storniert';
        if (!aktiv.isEmpty()) update aktiv;
        return aktiv;
    }

    /**
     * AK4 Warenannahme bedient offene Reservierungen automatisch:
     * Offene (Status=Aktiv, unterdeckt) Reservierungen der betroffenen Teile sortiert nach
     * Einsatz.Dringlichkeit (Dringlich zuerst), dann Start_Zeitpunkt (nächster Termin zuerst).
     * Eine Reservierung wird 'Bedient', wenn die physische ZL-Menge (Running-Summe über die
     * Warenannahme) sie deckt. Gib die Einsätze zurück, die dadurch VOLLSTÄNDIG bedient sind
     * (für die Disponenten-Info).
     */
    public static List<Id> allocateNachWarenannahme(Set<Id> ersatzteilIds, Decimal zukauf) {
        if (zukauf <= 0) return new List<Id>();
        List<Reservierung__c> offen = [
            SELECT Id, Ersatzteil__c, Einsatz__c, Menge__c, Unterdeckt__c,
                   Einsatz__r.Dringlichkeit__c, Einsatz__r.Start_Zeitpunkt__c, Einsatz__r.Name
            FROM Reservierung__c
            WHERE Ersatzteil__c IN :ersatzteilIds AND Status__c = 'Aktiv' AND Unterdeckt__c = true
            ORDER BY Einsatz__r.Dringlichkeit__c DESC, Einsatz__r.Start_Zeitpunkt__c ASC];
        if (offen.isEmpty()) return new List<Id>();

        // Physische Menge je Teil NACH der Warenannahme — der Aufrufer (Lagerbewegung-
        // Trigger) ruft dieses Verfahren NACH applyMovement auf.
        // WICHTIG (Run-2-Befund ak4): frei darf NICHT den Reserviert__c-Rollup
        // subtrahieren — dieser zaehlt die unterdeckten Aktiv-Reservierungen selbst
        // (genau die Kandidaten dieser Allokierung), dadurch wird frei negativ und
        // nie etwas bedient. Korrekt: frei = physische Menge - nur deckungs-
        // pflichtige Aktiv-Reservierungen (Unterdeckt=false).
        Map<Id, Decimal> deckungsPflicht = new Map<Id, Decimal>();
        for (AggregateResult ar : [
                SELECT Ersatzteil__c, SUM(Menge__c) s
                FROM Reservierung__c
                WHERE Ersatzteil__c IN :ersatzteilIds AND Status__c = 'Aktiv'
                  AND Unterdeckt__c = false
                GROUP BY Ersatzteil__c]) {
            deckungsPflicht.put((Id) ar.get('Ersatzteil__c'), (Decimal) ar.get('s'));
        }
        Map<Id, Decimal> freiJeTeil = new Map<Id, Decimal>();
        for (Lagerbestand__c z : [SELECT Id, Ersatzteil__c, Menge__c
                                  FROM Lagerbestand__c
                                  WHERE Lagerort_Typ__c = 'Zentrallager' AND Ersatzteil__c IN :ersatzteilIds]) {
            Decimal deckung = deckungsPflicht.containsKey(z.Ersatzteil__c) ? deckungsPflicht.get(z.Ersatzteil__c) : 0;
            freiJeTeil.put(z.Ersatzteil__c,
                (z.Menge__c == null ? 0 : z.Menge__c) - deckung);
        }
        // Running-Summe je Teil: Reservierungen werden in Prioritätsreihenfolge gedeckt,
        // bis die freie ZL-Menge aufgebraucht ist.
        Map<Id, Decimal> verbrauchtJeTeil = new Map<Id, Decimal>();
        List<Reservierung__c> bedient = new List<Reservierung__c>();
        Set<Id> vollstaendigEinsaetze = new Set<Id>();
        // Priorität: 'Dringlich' VOR 'Normal' — ORDER BY sortiert Picklists alphabetisch
        // ('Normal' < 'Dringlich'), also Dringlich-Gruppe zuerst ziehen; innerhalb jeder
        // Gruppe bleibt die ORDER-BY-Reihenfolge (Start_Zeitpunkt ASC) erhalten, weil
        // Apex-Listen-Reihenfolge beim Zwei-Pass-Vorziehen erhalten bleibt.
        List<Reservierung__c> sortiert = new List<Reservierung__c>();
        for (Reservierung__c r : offen) {
            if (r.Einsatz__r.Dringlichkeit__c == 'Dringlich') sortiert.add(r);
        }
        for (Reservierung__c r : offen) {
            if (r.Einsatz__r.Dringlichkeit__c != 'Dringlich') sortiert.add(r);
        }
        for (Reservierung__c r : sortiert) {
            Decimal frei = freiJeTeil.containsKey(r.Ersatzteil__c) ? freiJeTeil.get(r.Ersatzteil__c) : 0;
            Decimal verbraucht = verbrauchtJeTeil.containsKey(r.Ersatzteil__c) ? verbrauchtJeTeil.get(r.Ersatzteil__c) : 0;
            if (verbraucht + r.Menge__c <= frei) {
                r.Status__c = 'Bedient';
                r.Unterdeckt__c = false;
                bedient.add(r);
                verbrauchtJeTeil.put(r.Ersatzteil__c, verbraucht + r.Menge__c);
            }
        }
        if (!bedient.isEmpty()) update bedient;

        // Einsätze, deren RESERVIERUNGEN alle bedient/storniert sind und die noch
        // Aktiv-Reservierungen mit Unterdeckt=true hadern -> Info an Disposition.
        Set<Id> kandidaten = new Set<Id>();
        for (Reservierung__c r : bedient) kandidaten.add(r.Einsatz__c);
        for (Id eid : kandidaten) {
            Integer offenRest = [SELECT COUNT() FROM Reservierung__c
                                 WHERE Einsatz__c = :eid AND Status__c = 'Aktiv' AND Unterdeckt__c = true];
            if (offenRest == 0) vollstaendigEinsaetze.add(eid);
        }
        return new List<Id>(vollstaendigEinsaetze);
    }

    /**
     * AK3 Umbuchung (Techniker-Wechsel): liegt ein reserviertes Teil im Van des
     * BISHARIGEN Techniker (Lagerbestand Van-Zeile mit Menge > 0), dann Umlagerungs-Hinweis
     * ans Lager (Zeilen Teil/Menge/Van).
     */
    public static List<String> umlagerungshinweis(Id einsatzId, Id alterTechnikerId) {
        List<String> zeilen = new List<String>();
        if (alterTechnikerId == null) return zeilen;
        List<Reservierung__c> res = [SELECT Ersatzteil__c, Menge__c FROM Reservierung__c
                                     WHERE Einsatz__c = :einsatzId AND Status__c != 'Storniert'];
        if (res.isEmpty()) return zeilen;
        Set<Id> teilIds = new Set<Id>();
        for (Reservierung__c r : res) teilIds.add(r.Ersatzteil__c);
        Map<Id, String> teilNamen = new Map<Id, String>();
        for (Ersatzteil__c t : [SELECT Id, Name, Nummer__c FROM Ersatzteil__c WHERE Id IN :teilIds]) {
            teilNamen.put(t.Id, t.Nummer__c);
        }
        for (Lagerbestand__c v : [SELECT Id, Ersatzteil__c, Menge__c FROM Lagerbestand__c
                                  WHERE Lagerort_Typ__c = 'Techniker_Van'
                                    AND Techniker__c = :alterTechnikerId
                                    AND Ersatzteil__c IN :teilIds AND Menge__c > 0]) {
            zeilen.add((teilNamen.containsKey(v.Ersatzteil__c) ? teilNamen.get(v.Ersatzteil__c) : String.valueOf(v.Ersatzteil__c))
                + ' x ' + v.Menge__c);
        }
        return zeilen;
    }

    /**
     * AK3/AK5 Einsatzabschluss: restliche Aktiv-Reservierungen -> Storniert
     * ('Unbenutztes wird frei').
     */
    public static void loesueRestReservierungen(Id einsatzId) {
        storniereForEinsatz(einsatzId);
    }

    /**
     * Teile_Vollstaendig__c-Pflege: true wenn der Einsatz Reservierungen hat und keine
     * unterdeckte Aktiv-Reservierung mehr; false wenn eine unterdeckt ist; bei einem
     * Einsatz OHNE Reservierungen bleibt das Flag ungesetzt (null/false = 'nicht geplant').
     */
    public static void refreshTeileVollstaendig(Set<Id> einsatzIds) {
        if (einsatzIds == null || einsatzIds.isEmpty()) return;
        List<Einsatz__c> einsaetze = [SELECT Id, Teile_Vollstaendig__c FROM Einsatz__c WHERE Id IN :einsatzIds];
        // CASE WHEN ist in SOQL nicht zulaessig -> Zeilen holen und in Apex zaehlen.
        Map<Id, Integer> unterdeckt = new Map<Id, Integer>();
        Map<Id, Integer> gesamt = new Map<Id, Integer>();
        for (Reservierung__c r : [SELECT Einsatz__c, Unterdeckt__c FROM Reservierung__c
                                  WHERE Einsatz__c IN :einsatzIds AND Status__c = 'Aktiv']) {
            gesamt.put(r.Einsatz__c, gesamt.containsKey(r.Einsatz__c) ? gesamt.get(r.Einsatz__c) + 1 : 1);
            if (r.Unterdeckt__c) {
                unterdeckt.put(r.Einsatz__c, unterdeckt.containsKey(r.Einsatz__c) ? unterdeckt.get(r.Einsatz__c) + 1 : 1);
            }
        }
        List<Einsatz__c> zuAendern = new List<Einsatz__c>();
        for (Einsatz__c e : einsaetze) {
            if (!gesamt.containsKey(e.Id)) continue; // keine Reservierungen -> kein Aussagewert
            Boolean neu = !unterdeckt.containsKey(e.Id);
            if (e.Teile_Vollstaendig__c != neu) {
                e.Teile_Vollstaendig__c = neu;
                zuAendern.add(e);
            }
        }
        if (!zuAendern.isEmpty()) update zuAendern;
    }
}
