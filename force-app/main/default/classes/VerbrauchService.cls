/**
 * [SCRUM-566] Verbrauchsservice (AK5/AK6/AK8): Verbrauch geht vom Van-Bestand des
 * Einsatz-Technikers ab; nicht deckbare Anteile werden geklemmt (nie unter null) und
 * als Bestandsdifferenz + Meldung an das Lager übergeben ('nothing may get lost
 * silently'). Der Einsatzabschluss wird NIEMALS durch fehlenden Van-Bestand blockiert.
 * Zahlungspflichtig-Snapshot (D5/AK8): NOT Account.Wartungsvertrag__c des Einsatz-Kunden.
 *
 * @author developer-agent
 * @date 2026-12-26
 */
public without sharing class VerbrauchService {

    public static final String PS_LAGER = 'SCRUM566_Lager';
    public static final String PS_SERVICELEITUNG = 'SCRUM566_Serviceleitung';

    /**
     * Bucht alle frischen Verbrauch__c-Zeilen.
     * - Van-Zeile des Einsatz-Technikers je Teil suchen (Lagerort_Typ=Techniker_Van,
     *   Techniker=Einsatz.Techniker__c).
     * - FOR UPDATE (via LagerBestandService-Muster), Menge clampen: buchbar ist
     *   min(Verbrauch, Van-Bestand); Differenz -> Van_Fehlbetrag__c.
     * - Fehlbetrag > 0 -> Bestandsdifferenz__c (Status Offen) + Meldung ans Lager.
     * - Zahlungspflichtig__c-Snapshot aus Kunde__c.Wartungsvertrag__c.
     * - Lagerbewegung Typ 'Verbrauch' (Von=Van-Zeile, Einsatz-Bezug) nur für den
     *   tatsächlich gebuchten Anteil.
     */
    public static void book(List<Verbrauch__c> verbraeuche) {
        if (verbraeuche == null || verbraeuche.isEmpty()) return;

        Set<Id> einsatzIds = new Set<Id>();
        Set<Id> teilIds = new Set<Id>();
        for (Verbrauch__c v : verbraeuche) {
            einsatzIds.add(v.Einsatz__c);
            teilIds.add(v.Ersatzteil__c);
        }
        Map<Id, Einsatz__c> einsaetze = new Map<Id, Einsatz__c>([
            SELECT Id, Name, Techniker__c, Kunde__c, Kunde__r.Wartungsvertrag__c
            FROM Einsatz__c WHERE Id IN :einsatzIds]);

        // Van-Zeilen je (Techniker, Teil)
        Map<String, Id> vanRowByTeilTechniker = new Map<String, Id>(); // composite key: teilId + '-' + userId
        Set<Id> technikerIds = new Set<Id>();
        for (Einsatz__c e : einsaetze.values()) {
            if (e.Techniker__c != null) technikerIds.add(e.Techniker__c);
        }
        if (!technikerIds.isEmpty()) {
            for (Lagerbestand__c v : [
                    SELECT Id, Ersatzteil__c, Techniker__c, Menge__c
                    FROM Lagerbestand__c
                    WHERE Lagerort_Typ__c = 'Techniker_Van'
                      AND Techniker__c IN :technikerIds
                      AND Ersatzteil__c IN :teilIds]) {
                vanRowByTeilTechniker.put(v.Ersatzteil__c + '-' + v.Techniker__c, v.Id);
            }
        }

        Map<Id, String> technikerNamen = new Map<Id, String>();
        if (!technikerIds.isEmpty()) {
            for (User u : [SELECT Id, Name FROM User WHERE Id IN :technikerIds]) {
                technikerNamen.put(u.Id, u.Name);
            }
        }
        // The key for the message lookup below is teilId-technikerId; build it directly:
        Map<String, String> technikerNameByKey = new Map<String, String>();
        for (Id tid : technikerIds) {
            if (technikerNamen.containsKey(tid)) technikerNameByKey.put(tid, technikerNamen.get(tid));
        }

        // Zeilen mit FOR UPDATE sperren (Lock-Reihenfolge: Id-Sortierung, Haus-Muster).
        List<Id> vanIds = new List<Id>(vanRowByTeilTechniker.values());
        vanIds.sort();
        Map<Id, Lagerbestand__c> vanRows = new Map<Id, Lagerbestand__c>();
        if (!vanIds.isEmpty()) {
            LagerBestandService.suppressDirectEditGuard = true;
            try {
                for (Lagerbestand__c r : [SELECT Id, Ersatzteil__c, Techniker__c, Menge__c
                                          FROM Lagerbestand__c WHERE Id IN :vanIds FOR UPDATE]) {
                    vanRows.put(r.Id, r);
                }
            } finally {
                LagerBestandService.suppressDirectEditGuard = false;
            }
        }

        Map<Id, String> teilNamen = new Map<Id, String>();
        for (Ersatzteil__c t : [SELECT Id, Nummer__c FROM Ersatzteil__c WHERE Id IN :teilIds]) {
            teilNamen.put(t.Id, t.Nummer__c);
        }
        List<Lagerbestand__c> zuAktualisieren = new List<Lagerbestand__c>();
        List<Lagerbewegung__c> bewegungen = new List<Lagerbewegung__c>();
        List<Bestandsdifferenz__c> differenzen = new List<Bestandsdifferenz__c>();
        List<String> lagerMeldungen = new List<String>();
        List<Verbrauch__c> zuAktualisierenVerbrauch = new List<Verbrauch__c>();

        for (Verbrauch__c v : verbraeuche) {
            Einsatz__c e = einsaetze.get(v.Einsatz__c);
            Id vanId = v.Einsatz__c != null && e != null && e.Techniker__c != null
                ? vanRowByTeilTechniker.get(v.Ersatzteil__c + '-' + e.Techniker__c)
                : null;
            Decimal gebucht = v.Menge__c;
            if (vanId != null) {
                Lagerbestand__c row = vanRows.get(vanId);
                if (row != null && row.Menge__c > 0) {
                    Decimal verfuegbar = row.Menge__c;
                    gebucht = Math.min(v.Menge__c, verfuegbar);
                    row.Menge__c -= gebucht;
                    zuAktualisieren.add(row);
                } else {
                    gebucht = 0;
                }
            }
            Decimal fehlBetrag = v.Menge__c - gebucht;
            // Snapshot-Persistenz (D5/AK8) + Fehlbetrag: book() wird aus dem
            // After-Insert-Trigger mit Trigger.new aufgerufen — dort sind die
            // uebergebenen Records READ-ONLY (Run-3-Befund: FinalException
            // 'Record is read-only'). Deshalb frische Update-sObjects statt
            // Mutation; sonst bleibt der Zahlungspflicht-Wert nur im Speicher
            // und die Zahlungspflicht ist fuer Office unsichtbar.
            if (e != null && e.Kunde__c != null) {
                zuAktualisierenVerbrauch.add(new Verbrauch__c(
                    Id = v.Id,
                    Zahlungspflichtig__c = !e.Kunde__r.Wartungsvertrag__c,
                    Van_Fehlbetrag__c = fehlBetrag > 0 ? fehlBetrag : null));
            } else if (fehlBetrag > 0) {
                zuAktualisierenVerbrauch.add(new Verbrauch__c(
                    Id = v.Id, Van_Fehlbetrag__c = fehlBetrag));
            }
            if (fehlBetrag > 0) {
                Bestandsdifferenz__c d = new Bestandsdifferenz__c(
                    Ersatzteil__c = v.Ersatzteil__c,
                    Einsatz__c = v.Einsatz__c,
                    Techniker__c = (e != null ? e.Techniker__c : null),
                    Fehlbetrag__c = fehlBetrag,
                    Status__c = 'Offen');
                differenzen.add(d);
                lagerMeldungen.add(ErsatzteilNotify.bodyBestandsdifferenz(
                    teilNamen.containsKey(v.Ersatzteil__c) ? teilNamen.get(v.Ersatzteil__c)
                                                           : String.valueOf(v.Ersatzteil__c),
                    fehlBetrag.setScale(0).intValue(),
                    (e != null && e.Techniker__c != null && technikerNameByKey.containsKey(e.Techniker__c))
                        ? technikerNameByKey.get(e.Techniker__c) : 'unbekannt'));
            }
            if (gebucht > 0 && vanId != null) {
                bewegungen.add(new Lagerbewegung__c(
                    Bewegungstyp__c = 'Verbrauch',
                    Ersatzteil__c = v.Ersatzteil__c,
                    Bestand_Von__c = vanId,
                    Menge__c = gebucht,
                    Grund__c = 'Verbrauch bei Einsatz ' + (e != null ? e.Name : String.valueOf(v.Einsatz__c)),
                    Einsatz__c = v.Einsatz__c));
            }
        }

        if (!zuAktualisierenVerbrauch.isEmpty()) update zuAktualisierenVerbrauch;
        if (!zuAktualisieren.isEmpty()) {
            LagerBestandService.suppressDirectEditGuard = true;
            try {
                update zuAktualisieren;
            } finally {
                LagerBestandService.suppressDirectEditGuard = false;
            }
        }
        if (!differenzen.isEmpty()) insert differenzen;

        // Die Van-Menge ist oben bereits gesperrt und gemindert (FOR UPDATE). Die
        // Lagerbewegungen sind hier nur Auditspur (wer/wann/wie viele/warum) — der
        // LagerbewegungTrigger darf sie NICHT erneut an applyMovement übergeben
        // (Doppelbuchung), deshalb systemWrite-Flag.
        if (!bewegungen.isEmpty()) {
            LagerbewegungHandler.systemWrite = true;
            try {
                insert bewegungen;
            } finally {
                LagerbewegungHandler.systemWrite = false;
            }
        }

        if (!lagerMeldungen.isEmpty()) {
            ErsatzteilNotify.sendToPs(PS_LAGER, '[SCRUM-566] Bestandsdifferenz',
                String.join(lagerMeldungen, '\n'));
        }
    }

    /**
     * AK6 Wiederfehlschlag: dasselbe Teil innerhalb von 6 Monaten an demselben Gerät.
     * Gerät-Erkennung: Einsatz_Geraet__c des aktuellen UND des historischen Einsatzes.
     * Bulkified: eine SOQL über alle historischen Verbrauch__c der betroffenen Teilsammlung.
     * Gibt Meldungstexte zurück (Versand uebernimmt der Trigger/Caller an Serviceleitung).
     */
    public static List<String> checkWiederfehlschlag(List<Verbrauch__c> verbraeuche) {
        List<String> meldungen = new List<String>();
        if (verbraeuche == null || verbraeuche.isEmpty()) return meldungen;
        Set<Id> teilIds = new Set<Id>();
        Set<Id> einsatzIds = new Set<Id>();
        for (Verbrauch__c v : verbraeuche) {
            teilIds.add(v.Ersatzteil__c);
            einsatzIds.add(v.Einsatz__c);
        }
        Date grenze = Date.today().addMonths(-6);

        // Geräte je Einsatz (aktuell + historisch)
        Map<Id, Set<Id>> geraeteJeEinsatz = new Map<Id, Set<Id>>();
        for (Einsatz_Geraet__c eg : [SELECT Einsatz__c, Geraet__c FROM Einsatz_Geraet__c
                                     WHERE Einsatz__c IN :einsatzIds]) {
            Set<Id> s = geraeteJeEinsatz.get(eg.Einsatz__c);
            if (s == null) { s = new Set<Id>(); geraeteJeEinsatz.put(eg.Einsatz__c, s); }
            s.add(eg.Geraet__c);
        }
        // Historische Verbrauch__c derselben Teile within 6 Monaten (Fenster unten).
        Map<Id, List<Verbrauch__c>> historisch = new Map<Id, List<Verbrauch__c>>();
        for (Verbrauch__c h : [SELECT Id, Ersatzteil__c, Einsatz__c, CreatedDate
                               FROM Verbrauch__c
                               WHERE Ersatzteil__c IN :teilIds AND CreatedDate >= :grenze]) {
            List<Verbrauch__c> l = historisch.get(h.Ersatzteil__c);
            if (l == null) { l = new List<Verbrauch__c>(); historisch.put(h.Ersatzteil__c, l); }
            l.add(h);
        }
        // Geräte der historischen Einsätze
        Set<Id> histEinsatzIds = new Set<Id>();
        for (List<Verbrauch__c> l : historisch.values()) {
            for (Verbrauch__c h : l) histEinsatzIds.add(h.Einsatz__c);
        }
        Map<Id, Set<Id>> histGeraete = new Map<Id, Set<Id>>();
        if (!histEinsatzIds.isEmpty()) {
            for (Einsatz_Geraet__c eg : [SELECT Einsatz__c, Geraet__c FROM Einsatz_Geraet__c
                                         WHERE Einsatz__c IN :histEinsatzIds]) {
                Set<Id> s = histGeraete.get(eg.Einsatz__c);
                if (s == null) { s = new Set<Id>(); histGeraete.put(eg.Einsatz__c, s); }
                s.add(eg.Geraet__c);
            }
        }
        Map<Id, String> teilNamen = new Map<Id, String>();
        for (Ersatzteil__c t : [SELECT Id, Nummer__c FROM Ersatzteil__c WHERE Id IN :teilIds]) {
            teilNamen.put(t.Id, t.Nummer__c);
        }
        Map<Id, String> serialByGeraet = new Map<Id, String>();
        Set<Id> alleGeraete = new Set<Id>();
        for (Set<Id> s : geraeteJeEinsatz.values()) alleGeraete.addAll(s);
        for (Set<Id> s : histGeraete.values()) alleGeraete.addAll(s);
        if (!alleGeraete.isEmpty()) {
            for (Delivered_Device__c d : [SELECT Id, Serial_Number__c FROM Delivered_Device__c
                                          WHERE Id IN :alleGeraete]) {
                serialByGeraet.put(d.Id, d.Serial_Number__c);
            }
        }
        Map<Id, String> einsatzNamen = new Map<Id, String>();
        for (Einsatz__c e : [SELECT Id, Name FROM Einsatz__c WHERE Id IN :einsatzIds]) {
            einsatzNamen.put(e.Id, e.Name);
        }

        for (Verbrauch__c v : verbraeuche) {
            Set<Id> aktuelleGeraete = geraeteJeEinsatz.containsKey(v.Einsatz__c)
                ? geraeteJeEinsatz.get(v.Einsatz__c) : new Set<Id>();
            if (!historisch.containsKey(v.Ersatzteil__c)) continue;
            for (Verbrauch__c h : historisch.get(v.Ersatzteil__c)) {
                if (h.Id == v.Id) continue;
                if (Date.valueOf(h.CreatedDate) < grenze) continue;
                Set<Id> histG = histGeraete.containsKey(h.Einsatz__c) ? histGeraete.get(h.Einsatz__c) : new Set<Id>();
                for (Id g : aktuelleGeraete) {
                    if (histG.contains(g)) {
                        String serial = serialByGeraet.containsKey(g) ? serialByGeraet.get(g) : String.valueOf(g);
                        meldungen.add(ErsatzteilNotify.bodyWiederfehlschlag(
                            teilNamen.containsKey(v.Ersatzteil__c) ? teilNamen.get(v.Ersatzteil__c)
                                                                    : String.valueOf(v.Ersatzteil__c),
                            serial,
                            einsatzNamen.containsKey(v.Einsatz__c) ? einsatzNamen.get(v.Einsatz__c)
                                                                    : String.valueOf(v.Einsatz__c)));
                        break; // pro Teil+Einsatz eine Meldung genügt
                    }
                }
            }
        }
        return meldungen;
    }
}
