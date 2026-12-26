/**
 * [SCRUM-566] Handler für ReservierungTrigger: Van-Grenze, Unterdeckt,
 * Rollup, Rueckruf-Warnung (AK6, Datenbasis SCRUM-564, nur lesend).
 */
public without sharing class ReservierungHandler {

    public static void vorInsert(List<Reservierung__c> neue) {
        Set<Id> einsatzIds = new Set<Id>();
        for (Reservierung__c r : neue) einsatzIds.add(r.Einsatz__c);
        Map<Id, Einsatz__c> einsaetze = new Map<Id, Einsatz__c>(
            [SELECT Id, Techniker__c FROM Einsatz__c WHERE Id IN :einsatzIds]);

        // Van-Grenze (Anwendungslogik, kein Sharing): Techniker bucht nur eigene
        // Einsätze. Wer SCRUM566_Techniker-HOLDer ist und nicht der Techniker des
        // Einsatzes, darf nicht reservieren. Disposition/Lager sind nicht gehindert.
        Id userId = UserInfo.getUserId();
        for (Reservierung__c r : neue) {
            Einsatz__c e = einsaetze.get(r.Einsatz__c);
            if (e == null) {
                r.addError('Einsatz nicht gefunden.');
                continue;
            }
            if (e.Techniker__c != null && e.Techniker__c != userId && istNurTechniker()) {
                r.addError('Techniker duerfen nur fuer eigene Einsätze reservieren (Van-Grenze).');
            }
        }

        // Unterdeckt-Kennzeichnung + Meldungstexte (Service).
        List<String> meldungen = ReservierungsService.prepareNewReservierungen(neue);
        if (!meldungen.isEmpty()) {
            ErsatzteilNotify.sendToPs(ReservierungsService.PS_DISPOSITION,
                '[SCRUM-566] Unterdeckte Reservierung', String.join(meldungen, '\n'));
        }
    }

    /** True, wenn der aktuelle User NUR das Techniker-PS hat (kein Lager/Disposition). */
    private static Boolean istNurTechniker() {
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

    public static void nachInsert(List<Reservierung__c> neue) {
        Set<Id> teilIds = new Set<Id>();
        Set<Id> einsatzIds = new Set<Id>();
        for (Reservierung__c r : neue) {
            teilIds.add(r.Ersatzteil__c);
            einsatzIds.add(r.Einsatz__c);
        }
        ReservierungsService.recomputeReserviert(teilIds);
        ReservierungsService.refreshTeileVollstaendig(einsatzIds);
        pruefeRueckrufWarnung(neue);
    }

    public static void nachUpdate(List<Reservierung__c> neue, Map<Id, Reservierung__c> oldMap) {
        Set<Id> teilIds = new Set<Id>();
        Set<Id> einsatzIds = new Set<Id>();
        Boolean relevant = false;
        for (Reservierung__c r : neue) {
            Reservierung__c old = oldMap.get(r.Id);
            if (old != null && (old.Status__c != r.Status__c || old.Unterdeckt__c != r.Unterdeckt__c)) {
                relevant = true;
            }
            teilIds.add(r.Ersatzteil__c);
            einsatzIds.add(r.Einsatz__c);
        }
        if (!relevant) return;
        ReservierungsService.recomputeReserviert(teilIds);
        ReservierungsService.refreshTeileVollstaendig(einsatzIds);
    }

    public static void nachDelete(List<Reservierung__c> geloescht) {
        Set<Id> teilIds = new Set<Id>();
        Set<Id> einsatzIds = new Set<Id>();
        for (Reservierung__c r : geloescht) {
            teilIds.add(r.Ersatzteil__c);
            einsatzIds.add(r.Einsatz__c);
        }
        ReservierungsService.recomputeReserviert(teilIds);
        ReservierungsService.refreshTeileVollstaendig(einsatzIds);
    }

    /**
     * AK6 Rueckruf-Warnung: fuer den Einsatz des Teils offene Rueckrufe am Geraet
     * (Einsatz_Geraet__c -> Delivered_Device__c -> Affected_Device__c, Status Open).
     * Idempotenz ueber Einsatz__c.Rueckruf_Warnung_Gesendet__c. Nur lesend auf
     * Recall-Objekten (PO-Kommentar).
     */
    private static void pruefeRueckrufWarnung(List<Reservierung__c> neue) {
        Set<Id> einsatzIds = new Set<Id>();
        for (Reservierung__c r : neue) einsatzIds.add(r.Einsatz__c);
        List<Einsatz__c> kandidaten = [
            SELECT Id, Name, Rueckruf_Warnung_Gesendet__c FROM Einsatz__c
            WHERE Id IN :einsatzIds AND Rueckruf_Warnung_Gesendet__c = false];
        if (kandidaten.isEmpty()) return;

        Map<Id, Set<Id>> geraeteJeEinsatz = new Map<Id, Set<Id>>();
        for (Einsatz_Geraet__c eg : [SELECT Einsatz__c, Geraet__c FROM Einsatz_Geraet__c
                                     WHERE Einsatz__c IN :kandidaten]) {
            Set<Id> s = geraeteJeEinsatz.get(eg.Einsatz__c);
            if (s == null) { s = new Set<Id>(); geraeteJeEinsatz.put(eg.Einsatz__c, s); }
            s.add(eg.Geraet__c);
        }
        Set<Id> alleGeraete = new Set<Id>();
        for (Set<Id> s : geraeteJeEinsatz.values()) alleGeraete.addAll(s);
        if (alleGeraete.isEmpty()) return;

        Map<Id, List<String>> serialJeEinsatz = new Map<Id, List<String>>();
        // Geraet -> Einsatz-Zuordnung VORAB bulkified (kein SOQL-in-loop).
        Map<Id, Set<Id>> einsaetzeJeGeraet = new Map<Id, Set<Id>>();
        for (Einsatz_Geraet__c eg : [SELECT Einsatz__c, Geraet__c FROM Einsatz_Geraet__c
                                     WHERE Geraet__c IN :alleGeraete]) {
            Set<Id> s = einsaetzeJeGeraet.get(eg.Geraet__c);
            if (s == null) { s = new Set<Id>(); einsaetzeJeGeraet.put(eg.Geraet__c, s); }
            s.add(eg.Einsatz__c);
        }
        for (Affected_Device__c ad : [
                SELECT Device__c, Device__r.Serial_Number__c, Status__c
                FROM Affected_Device__c
                WHERE Device__c IN :alleGeraete AND Status__c = 'Open']) {
            Set<Id> einsaetze = einsaetzeJeGeraet.get(ad.Device__c);
            if (einsaetze == null) continue;
            for (Id eid : einsaetze) {
                List<String> l = serialJeEinsatz.get(eid);
                if (l == null) { l = new List<String>(); serialJeEinsatz.put(eid, l); }
                if (ad.Device__r.Serial_Number__c != null && !l.contains(ad.Device__r.Serial_Number__c)) {
                    l.add(ad.Device__r.Serial_Number__c);
                }
            }
        }
        if (serialJeEinsatz.isEmpty()) return;

        List<Einsatz__c> zuSetzen = new List<Einsatz__c>();
        List<String> meldungen = new List<String>();
        for (Einsatz__c e : kandidaten) {
            if (serialJeEinsatz.containsKey(e.Id)) {
                e.Rueckruf_Warnung_Gesendet__c = true;
                zuSetzen.add(e);
                meldungen.add(ErsatzteilNotify.bodyRueckrufWarnung(e.Name, serialJeEinsatz.get(e.Id)));
            }
        }
        if (!zuSetzen.isEmpty()) update zuSetzen;
        if (!meldungen.isEmpty()) {
            ErsatzteilNotify.sendToPs('SCRUM566_Techniker', '[SCRUM-566] Offener Rueckruf am Geraet',
                String.join(meldungen, '\n'));
        }
    }
}
