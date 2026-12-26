/**
 * [SCRUM-566] Handler für InventurTrigger + InventurPositionTrigger (AK9/D4).
 *
 * Status-Guard: nur SCRUM566_Serviceleitung-Holder setzen 'Freigegeben'.
 * Nach Freigabe: pro Position mit Differenz != 0 und Korrektur_Gebucht__c = false
 * eine Inventur_Korrektur-Bewegung buchen (Differenz-Bewegung auf die dann
 * aktuelle Menge — D4), dann Status -> Abgeschlossen. Nicht buchbare Korrekturen
 * (negative Differenz groesser als Bestand) lassen die Position offen und werden
 * per Meldung an Lager + Serviceleitung benannt.
 */
public without sharing class InventurHandler {

    public static final String PS_SERVICELEITUNG = 'SCRUM566_Serviceleitung';
    public static final String PS_LAGER = 'SCRUM566_Lager';

    /** D4: Snapshot zum Erfassungszeitpunkt — wenn Gezaehlt__c neu gesetzt/geaendert. */
    public static void snapshotSystemMenge(List<Inventur_Position__c> neue, Boolean isUpdate,
                                           Map<Id, Inventur_Position__c> oldMap) {
        Set<Id> teilIds = new Set<Id>();
        List<Inventur_Position__c> zuSnapshotten = new List<Inventur_Position__c>();
        for (Inventur_Position__c p : neue) {
            Boolean gezaehltNeu = p.Gezaehlt__c != null;
            Boolean gezaehltGeaendert = isUpdate && oldMap != null && oldMap.containsKey(p.Id)
                && oldMap.get(p.Id).Gezaehlt__c != p.Gezaehlt__c;
            if (gezaehltNeu && (gezaehltGeaendert || oldMap == null || !oldMap.containsKey(p.Id))) {
                zuSnapshotten.add(p);
                if (p.Ersatzteil__c != null) teilIds.add(p.Ersatzteil__c);
            }
        }
        if (zuSnapshotten.isEmpty()) return;
        Map<Id, Lagerbestand__c> zlByTeil = new Map<Id, Lagerbestand__c>();
        for (Lagerbestand__c z : [SELECT Id, Ersatzteil__c, Menge__c FROM Lagerbestand__c
                                  WHERE Lagerort_Typ__c = 'Zentrallager' AND Ersatzteil__c IN :teilIds]) {
            zlByTeil.put(z.Ersatzteil__c, z);
        }
        for (Inventur_Position__c p : zuSnapshotten) {
            Lagerbestand__c z = zlByTeil.get(p.Ersatzteil__c);
            p.System_Menge__c = (z != null) ? z.Menge__c : 0;
        }
    }

    /** Nur Serviceleitung-Holder duerfen 'Freigegeben' setzen; Bestaetigung festigen. */
    public static void checkStatusGuard(List<Inventur__c> neue, Map<Id, Inventur__c> oldMap) {
        Boolean setztFreigabe = false;
        for (Inventur__c i : neue) {
            Inventur__c alt = oldMap.get(i.Id);
            if (alt != null && alt.Status__c != 'Freigegeben' && i.Status__c == 'Freigegeben') {
                setztFreigabe = true;
            }
        }
        if (!setztFreigabe) return;
        if (!istServiceleitung()) {
            for (Inventur__c i : neue) {
                Inventur__c alt = oldMap.get(i.Id);
                if (alt != null && alt.Status__c != 'Freigegeben' && i.Status__c == 'Freigegeben') {
                    i.addError('Nur die Serviceleitung kann die Inventur bestaetigen (Freigegeben).');
                }
            }
        } else {
            for (Inventur__c i : neue) {
                Inventur__c alt = oldMap.get(i.Id);
                if (alt != null && alt.Status__c != 'Freigegeben' && i.Status__c == 'Freigegeben') {
                    i.Bestaetigt_von__c = UserInfo.getUserId();
                    i.Bestaetigt_am__c = DateTime.now();
                }
            }
        }
    }

    private static Boolean istServiceleitung() {
        for (PermissionSetAssignment a : [
                SELECT Id FROM PermissionSetAssignment
                WHERE AssigneeId = :UserInfo.getUserId()
                  AND PermissionSet.Name = :PS_SERVICELEITUNG]) {
            return true;
        }
        return false;
    }

    /** Nach Freigabe: Korrektur-Buchungen (D4) + Advance auf Abgeschlossen. */
    public static void nachFreigabe(List<Inventur__c> neue, Map<Id, Inventur__c> oldMap) {
        Set<Id> freigegeben = new Set<Id>();
        for (Inventur__c i : neue) {
            Inventur__c alt = oldMap.get(i.Id);
            if (alt != null && alt.Status__c != 'Freigegeben' && i.Status__c == 'Freigegeben') {
                freigegeben.add(i.Id);
            }
        }
        if (freigegeben.isEmpty()) return;

        List<Inventur_Position__c> positionen = [
            SELECT Id, Inventur__c, Ersatzteil__c, Gezaehlt__c, System_Menge__c, Differenz__c,
                   Korrektur_Gebucht__c
            FROM Inventur_Position__c
            WHERE Inventur__c IN :freigegeben AND Korrektur_Gebucht__c = false];

        // ZL-Zeilen je Teil (FOR UPDATE nicht noetig hier — applyMovement lockt).
        Set<Id> teilIds = new Set<Id>();
        for (Inventur_Position__c p : positionen) teilIds.add(p.Ersatzteil__c);
        Map<Id, Lagerbestand__c> zlByTeil = new Map<Id, Lagerbestand__c>();
        if (!teilIds.isEmpty()) {
            for (Lagerbestand__c z : [SELECT Id, Ersatzteil__c, Menge__c FROM Lagerbestand__c
                                      WHERE Lagerort_Typ__c = 'Zentrallager' AND Ersatzteil__c IN :teilIds]) {
                zlByTeil.put(z.Ersatzteil__c, z);
            }
        }

        List<Lagerbewegung__c> buchungen = new List<Lagerbewegung__c>();
        List<Inventur_Position__c> gebucht = new List<Inventur_Position__c>();
        List<String> probleme = new List<String>();
        Map<Id, Inventur__c> inventurById = new Map<Id, Inventur__c>();
        for (Inventur__c i : neue) {
            if (freigegeben.contains(i.Id)) inventurById.put(i.Id, i);
        }

        for (Inventur_Position__c p : positionen) {
            Decimal differenz = p.Differenz__c;
            if (differenz == null || differenz == 0) continue;
            Lagerbestand__c zl = zlByTeil.get(p.Ersatzteil__c);
            if (zl == null) {
                probleme.add('Position ' + p.Id + ': kein ZL-Bestand fuer das Teil — nicht buchbar.');
                continue;
            }
            Inventur__c inv = inventurById.get(p.Inventur__c);
            String grund = 'Inventur-Korrektur ' + (inv != null ? inv.Name : String.valueOf(p.Inventur__c))
                + ' (gezaehlt ' + p.Gezaehlt__c + ', Snapshot ' + p.System_Menge__c + ')';
            if (differenz > 0) {
                buchungen.add(new Lagerbewegung__c(
                    Bewegungstyp__c = 'Inventur_Korrektur',
                    Ersatzteil__c = p.Ersatzteil__c,
                    Bestand_Nach__c = zl.Id,
                    Menge__c = differenz,
                    Grund__c = grund));
            } else {
                Decimal betaug = -differenz;
                if (zl.Menge__c < betaug) {
                    // Nie unter null: Position bleibt offen, Problem wird benannt.
                    probleme.add('Position ' + p.Id + ': Korrektur ' + differenz + ' wuerde Bestand '
                        + zl.Menge__c + ' unter null senken — Position bleibt offen.');
                    continue;
                }
                buchungen.add(new Lagerbewegung__c(
                    Bewegungstyp__c = 'Inventur_Korrektur',
                    Ersatzteil__c = p.Ersatzteil__c,
                    Bestand_Von__c = zl.Id,
                    Menge__c = betaug,
                    Grund__c = grund));
            }
            gebucht.add(p);
        }

        if (!buchungen.isEmpty()) {
            try {
                insert buchungen; // LagerbewegungTrigger bucht die Korrektur (FOR UPDATE)
                for (Inventur_Position__c p : gebucht) p.Korrektur_Gebucht__c = true;
                update gebucht;
            } catch (Exception e) {
                probleme.add('Korrektur-Buchung fehlgeschlagen: ' + e.getMessage());
            }
        }

        // Advance nur wenn alles gebucht ist (Positionen mit Differenz 0 zaehlen nicht).
        Boolean alleGebucht = true;
        for (Inventur_Position__c p : positionen) {
            if (p.Differenz__c != null && p.Differenz__c != 0 && !p.Korrektur_Gebucht__c) {
                alleGebucht = false;
            }
        }
        if (alleGebucht) {
            // Trigger.new ist im After-Update READ-ONLY — frische Update-sObjects
            // statt Mutation (gleicher Befund wie VerbrauchService.book, Run-4).
            List<Inventur__c> zuSchliessen = new List<Inventur__c>();
            for (Inventur__c i : neue) {
                if (freigegeben.contains(i.Id) && i.Status__c == 'Freigegeben') {
                    zuSchliessen.add(new Inventur__c(Id = i.Id, Status__c = 'Abgeschlossen'));
                }
            }
            if (!zuSchliessen.isEmpty()) update zuSchliessen;
        }
        if (!probleme.isEmpty()) {
            String meldung = String.join(probleme, '\n');
            ErsatzteilNotify.sendToPs(PS_LAGER, '[SCRUM-566] Inventur-Korrektur nicht buchbar', meldung);
            ErsatzteilNotify.sendToPs(PS_SERVICELEITUNG, '[SCRUM-566] Inventur-Korrektur nicht buchbar', meldung);
        }
    }
}
