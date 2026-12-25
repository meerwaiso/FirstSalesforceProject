/**
 * SCRUM-565: Vorschlags-Ranking fuer die Disposition (D3/D4) + Technikersicht.
 *
 * Vorschlag ist REIN SUGGESTIV (PO: "Der Disponent entscheidet, das System
 * schlaegt nur vor") - die Hartsperre sitzt im EinsatzHandler-Before-Trigger;
 * dieser Service waehlt dieselben Regeln fuer die Auswahl der Kandidaten.
 *
 * House-Patterns:
 *  - `without sharing` (Quirks-Skill 564): liest Einsaetze/Qualifikationen/
 *    Abwesenheiten FREMDER User - mit sharing ware "Zeile nicht sichtbar"
 *    still zur falschen Entscheidung.
 *  - PS-Holder-Query ueber Join-Feld PermissionSet.Name (Design-Komponente 4:
 *    NICHT PermissionSetName).
 *  - Match-Regel Qualifikation: trim + case-insensitive (D2; equalsIgnoreCase
 *    trimmt NICHT selbst - beide Seiten trimmen, gemessen 25.12.2026).
 *  - Tag-Bereich "heute bis +7 Tage" (AC Technikersicht) ueber lokale
 *    Datumsfenster; DateTime.format() ist bereits lokal (gemessen).
 */
public without sharing class EinsatzVorschlagService {

    /** 8-Stunden-Arbeitstag (D4). */
    public static final Decimal ARBEITSTAG_STUNDEN = 8.0;
    /** 1 h Fahrtzeit-Puffer je Kundenwechsel (D4). */
    public static final Integer FAHRPUFFER_STUNDEN = 1;
    /** Technikersicht: heute bis +7 Tage (AC). */
    public static final Integer MEINE_TAGE = 7;

    /** Ein Vorschlag je Kandidaten-Techniker. */
    public class Vorschlag {
        @AuraEnabled public Id userId;
        @AuraEnabled public String name;
        @AuraEnabled public Boolean kenntKunden;
        @AuraEnabled public Decimal freieStunden;
        @AuraEnabled public Integer rank;
    }

    /** Zeile fuer die Technikersicht (LWC meineEinsaetze). */
    public class MeineEinsatz {
        @AuraEnabled public Id id;
        @AuraEnabled public String status;
        @AuraEnabled public DateTime start;
        @AuraEnabled public DateTime ende;
        @AuraEnabled public String kundeName;
        @AuraEnabled public String adresse;
        @AuraEnabled public String ansprechpartner;
        @AuraEnabled public String geraete;
        @AuraEnabled public String beschreibung;
        @AuraEnabled public String dringlichkeit;
    }

    // ============================================================ VORSCHLAG

    /**
     * Kandidaten fuer einen GESPEICHERTEN Einsatz (Disposition setzt Techniker__c
     * manuell; Ranking D3: kennt Kunde absteigend, dann freie Zeit absteigend,
     * Tie-Break User-Id AUFSTEIGEND - Id-Ordnung ist NICHT Erstellungsordnung,
     * Formulierung fuer Spec/Test exakt so halten).
     */
    @AuraEnabled
    public static List<Vorschlag> getVorschlaege(Id einsatzId) {
        pruefeZugriff();
        if (einsatzId == null) {
            throw new AuraHandledException('SCRUM-565: EinsatzId fehlt.');
        }
        List<Einsatz__c> gefunden = [
                SELECT Id, Kunde__c, Start_Zeitpunkt__c, Ende_Zeitpunkt__c,
                       Geschaetzte_Dauer__c, Qualifikation_Benoetigt__c, Status__c
                FROM Einsatz__c WHERE Id = :einsatzId LIMIT 1];
        Einsatz__c e = gefunden.isEmpty() ? null : gefunden[0];
        if (e == null || e.Start_Zeitpunkt__c == null || e.Kunde__c == null) {
            throw new AuraHandledException(
                'SCRUM-565: Einsatz braucht Kunde + Start-Zeitpunkt fuer einen Vorschlag.');
        }
        return berechneVorschlaege(e.Kunde__c, e.Start_Zeitpunkt__c, e.Ende_Zeitpunkt__c,
            e.Geschaetzte_Dauer__c, e.Qualifikation_Benoetigt__c);
    }

    /** Kern des Rankings - auch aus Tests aufrufbar (test-sichtbar). */
    @TestVisible
    public static List<Vorschlag> berechneVorschlaege(Id kundeId, DateTime start,
            DateTime ende, Decimal dauer, String qualifikationBenoetigt) {
        Date tag = EinsatzHandler.localDate(start);
        if (tag == null) { return new List<Vorschlag>(); }

        // 1) Kandidaten = User mit Techniker-PS.
        Set<Id> kandidaten = new Set<Id>();
        for (PermissionSetAssignment p : [
                SELECT AssigneeId FROM PermissionSetAssignment
                WHERE PermissionSet.Name = 'SCRUM565_Einsatz_Techniker']) {
            if (p.AssigneeId != null) { kandidaten.add(p.AssigneeId); }
        }
        if (kandidaten.isEmpty()) { return new List<Vorschlag>(); }

        Map<Id, User> userById = new Map<Id, User>([
                SELECT Id, Name FROM User WHERE Id IN :kandidaten]);

        // 2) Qualifikationen der Kandidaten (1 SOQL).
        Map<Id, List<Techniker_Qualifikation__c>> qualsByTech =
            new Map<Id, List<Techniker_Qualifikation__c>>();
        for (Techniker_Qualifikation__c q : [
                SELECT Techniker__c, Qualifikation__c, Gueltig_Bis__c
                FROM Techniker_Qualifikation__c WHERE Techniker__c IN :kandidaten]) {
            if (!qualsByTech.containsKey(q.Techniker__c)) {
                qualsByTech.put(q.Techniker__c, new List<Techniker_Qualifikation__c>());
            }
            qualsByTech.get(q.Techniker__c).add(q);
        }

        // 3) Abwesenheiten (1 SOQL, Fenster ueberlappt den Einsatztag).
        Set<Id> absente = new Set<Id>();
        for (Absence__c a : [
                SELECT Absent_User__c, Start__c, End__c FROM Absence__c
                WHERE Absent_User__c IN :kandidaten]) {
            Date von = a.Start__c;
            Date bis = (a.End__c != null) ? a.End__c : von;
            if (von != null && von <= tag && tag <= bis) { absente.add(a.Absent_User__c); }
        }

        // 4) Einsaetze der Kandidaten am Einsatztag + Kunden-Kenntnis (je 1 SOQL).
        Decimal dauerStunden = (dauer != null) ? dauer : 0;
        Map<Id, List<Einsatz__c>> einsaetzeAmTag = new Map<Id, List<Einsatz__c>>();
        for (Einsatz__c x : [
                SELECT Id, Techniker__c, Kunde__c, Start_Zeitpunkt__c, Ende_Zeitpunkt__c,
                       Geschaetzte_Dauer__c, Status__c
                FROM Einsatz__c
                WHERE Techniker__c IN :kandidaten
                  AND Status__c NOT IN ('Abgeschlossen', 'Abgesagt')
                  AND Start_Zeitpunkt__c >= :DateTime.newInstance(tag, Time.newInstance(0, 0, 0, 0))
                  AND Start_Zeitpunkt__c < :DateTime.newInstance(tag.addDays(1), Time.newInstance(0, 0, 0, 0))]) {
            if (!einsaetzeAmTag.containsKey(x.Techniker__c)) {
                einsaetzeAmTag.put(x.Techniker__c, new List<Einsatz__c>());
            }
            einsaetzeAmTag.get(x.Techniker__c).add(x);
        }
        Set<Id> kenntKunden = new Set<Id>();
        for (Einsatz__c alt : [
                SELECT Techniker__c FROM Einsatz__c
                WHERE Kunde__c = :kundeId AND Status__c = 'Abgeschlossen'
                  AND Techniker__c IN :kandidaten]) {
            if (alt.Techniker__c != null) { kenntKunden.add(alt.Techniker__c); }
        }

        // 5) Filtern + Bewertung.
        List<Vorschlag> ergebnis = new List<Vorschlag>();
        for (Id techId : kandidaten) {
            if (absente.contains(techId)) { continue; }
            if (!String.isBlank(qualifikationBenoetigt)
                && !EinsatzHandler.qualifikationGueltig(
                        qualsByTech.get(techId), qualifikationBenoetigt, tag)) {
                continue;
            }
            List<Einsatz__c> meine = einsaetzeAmTag.get(techId);
            if (meine == null) { meine = new List<Einsatz__c>(); }

            // Terminkonflikt: gleiche Regeln wie Gate c (Ueberlappung / 1h Fahrt).
            boolean konflikt = false;
            for (Einsatz__c x : meine) {
                if (x.Start_Zeitpunkt__c == null || x.Ende_Zeitpunkt__c == null) { continue; }
                if (start < x.Ende_Zeitpunkt__c && ende > x.Start_Zeitpunkt__c) {
                    konflikt = true; break;
                }
                if (x.Kunde__c != null && kundeId != null && x.Kunde__c != kundeId) {
                    Long luecke = (start >= x.Ende_Zeitpunkt__c)
                        ? start.getTime() - x.Ende_Zeitpunkt__c.getTime()
                        : x.Start_Zeitpunkt__c.getTime() - ende.getTime();
                    if (luecke < EinsatzHandler.FAHRPUFFER_SEKUNDEN * 1000L) {
                        konflikt = true; break;
                    }
                }
            }
            if (konflikt) { continue; }

            // Restkapazitaet (D4, advisory): 8h - gebuchte Dauer - Fahrtpuffer.
            Decimal gebucht = 0;
            Set<Id> kundenAmTag = new Set<Id>{kundeId};
            for (Einsatz__c x : meine) {
                if (x.Geschaetzte_Dauer__c != null) { gebucht += x.Geschaetzte_Dauer__c; }
                if (x.Kunde__c != null) { kundenAmTag.add(x.Kunde__c); }
            }
            Decimal fahrtpuffer = (kundenAmTag.size() - 1) * Decimal.valueOf(FAHRPUFFER_STUNDEN);
            Decimal frei = ARBEITSTAG_STUNDEN - gebucht - fahrtpuffer;
            if (frei < dauerStunden) { continue; } // nie vorschlagen ohne Zeit

            User u = userById.get(techId);
            Vorschlag v = new Vorschlag();
            v.userId = techId;
            v.name = (u != null) ? u.Name : techId;
            v.kenntKunden = kenntKunden.contains(techId);
            v.freieStunden = frei;
            ergebnis.add(v);
        }

        // 6) Ranking D3: kennt Kunde DESC, freie Zeit DESC, User-Id ASC.
        ergebnis.sort(new RankingComparator());
        Integer i = 0;
        for (Vorschlag v : ergebnis) { v.rank = ++i; }
        return ergebnis;
    }

    private class RankingComparator implements Comparator<Vorschlag> {
        public Integer compare(Vorschlag a, Vorschlag b) {
            if (a.kenntKunden != b.kenntKunden) {
                return a.kenntKunden ? -1 : 1; // kennt Kunde zuerst (DESC)
            }
            // meiste Zeit zuerst (DESC) — Decimal hat kein sichtbares
            // compareTo (compile-gemessen 25.12.2026): Vergleich operatoren.
            if (b.freieStunden > a.freieStunden) { return -1; }
            if (b.freieStunden < a.freieStunden) { return 1; }
            // Tie-Break: Id AUFSTEIGEND (Id hat kein compareTo - String-Vergleich)
            return String.valueOf(a.userId).compareTo(String.valueOf(b.userId));
        }
    }

    // ============================================================ TECHNIKSICHT

    /**
     * Eigene Einsaetze von heute bis +7 Tage (AC Technikersicht) mit Kunde,
     * Adresse, Ansprechpartner, Geraeten und Problem-Beschreibung. Filter
     * Techniker__c = laufender User; `without sharing` weil der Einsatz auch
     * dann sichtbar sein muss, wenn er einem fremden Owner gehoert
     * (Quirks 564).
     */
    @AuraEnabled
    public static List<MeineEinsatz> getMeineEinsaetze() {
        pruefeZugriff();
        Id mich = UserInfo.getUserId();
        Date heute = Date.today();
        List<Einsatz__c> reihen = [
                SELECT Id, Status__c, Start_Zeitpunkt__c, Ende_Zeitpunkt__c,
                       Dringlichkeit__c, Auftrag_Beschreibung__c, Kunde__c,
                       Kunde__r.Name, Kunde__r.ShippingStreet, Kunde__r.ShippingCity,
                       Kunde__r.ShippingPostalCode,
                       Kunde__r.Besuch_Anmeldung_Ansprechpartner__c,
                       Kunde__r.Ansprechpartner_Name__c
                FROM Einsatz__c
                WHERE Techniker__c = :mich
                  AND Status__c NOT IN ('Abgeschlossen', 'Abgesagt')
                  AND Start_Zeitpunkt__c >= :DateTime.newInstance(heute, Time.newInstance(0, 0, 0, 0))
                  AND Start_Zeitpunkt__c < :DateTime.newInstance(
                        heute.addDays(MEINE_TAGE + 1), Time.newInstance(0, 0, 0, 0))
                ORDER BY Start_Zeitpunkt__c ASC];

        // Geraete je Einsatz in ZWEITER Query (kein Subquery: der Kind-
        // Relationship-Name des MD-Junctions ist nicht repo-verifiziert;
        // direkte Query ueber das Junction ist robust, Techniker-PS hat R
        // auf Einsatz_Geraet__c).
        Set<Id> einsatzIds = new Set<Id>();
        for (Einsatz__c e : reihen) { einsatzIds.add(e.Id); }
        Map<Id, List<String>> geraeteByEinsatz = new Map<Id, List<String>>();
        if (!einsatzIds.isEmpty()) {
            for (Einsatz_Geraet__c g : [
                    SELECT Einsatz__c, Geraet__r.Serial_Number__c,
                           Geraet__r.Product__r.Name
                    FROM Einsatz_Geraet__c
                    WHERE Einsatz__c IN :einsatzIds]) {
                if (!geraeteByEinsatz.containsKey(g.Einsatz__c)) {
                    geraeteByEinsatz.put(g.Einsatz__c, new List<String>());
                }
                if (g.Geraet__r != null && g.Geraet__r.Serial_Number__c != null) {
                    String zelle = g.Geraet__r.Serial_Number__c;
                    if (g.Geraet__r.Product__r != null
                        && g.Geraet__r.Product__r.Name != null) {
                        zelle += ' (' + g.Geraet__r.Product__r.Name + ')';
                    }
                    geraeteByEinsatz.get(g.Einsatz__c).add(zelle);
                }
            }
        }

        List<MeineEinsatz> ergebnis = new List<MeineEinsatz>();
        for (Einsatz__c e : reihen) {
            MeineEinsatz m = new MeineEinsatz();
            m.id = e.Id;
            m.status = e.Status__c;
            m.start = e.Start_Zeitpunkt__c;
            m.ende = e.Ende_Zeitpunkt__c;
            m.dringlichkeit = e.Dringlichkeit__c;
            m.beschreibung = e.Auftrag_Beschreibung__c;
            if (e.Kunde__r != null) {
                m.kundeName = e.Kunde__r.Name;
                m.adresse = buildAdresse(e.Kunde__r);
                m.ansprechpartner = ersteNonBlank(new String[]{
                    e.Kunde__r.Besuch_Anmeldung_Ansprechpartner__c,
                    e.Kunde__r.Ansprechpartner_Name__c});
            }
            List<String> geraete = geraeteByEinsatz.get(e.Id);
            m.geraete = (geraete != null) ? String.join(geraete, ', ') : null;
            ergebnis.add(m);
        }
        return ergebnis;
    }

    private static String buildAdresse(Account a) {
        List<String> teile = new List<String>();
        if (a.ShippingStreet != null) { teile.add(a.ShippingStreet); }
        String ort = ersteNonBlank(new List<String>{a.ShippingPostalCode, null});
        if (a.ShippingCity != null) {
            ort = (ort != null) ? ort + ' ' + a.ShippingCity : a.ShippingCity;
        }
        if (ort != null) { teile.add(ort); }
        return String.join(teile, ', ');
    }

    private static String ersteNonBlank(List<String> werte) {
        for (String s : werte) {
            if (!String.isBlank(s)) { return s; }
        }
        return null;
    }

    // ============================================================ ZUGRIFF

    /**
     * Leichter Zugriffs-Guard: nur Holder einer SCRUM565-Einsatz-PS duerfen
     * Vorschlaege/Technikersicht abrufen (1 SOQL ueber den eigenen User).
     */
    private static void pruefeZugriff() {
        Integer anzahl = [
                SELECT COUNT() FROM PermissionSetAssignment
                WHERE AssigneeId = :UserInfo.getUserId()
                  AND PermissionSet.Name LIKE 'SCRUM565_Einsatz_%'];
        if (anzahl == 0) {
            throw new AuraHandledException(
                'SCRUM-565: Keine Berechtigung fuer die Einsatzplanung.');
        }
    }
}
