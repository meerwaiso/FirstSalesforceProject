/**
 * [SCRUM-566] Handler für LagerbestandTrigger: Eindeutigkeit, Direkt-Edit-Guard
 * auf Menge__c, AK7 Mindestmeldung nach Mengenänderung.
 */
public without sharing class LagerbestandHandler {

    /**
     * Eindeutigkeit je (Ersatzteil__c, Lagerort_Typ__c, Techniker__c):
     * genau eine Zeile je Kombination. Bulkified: eine Query über alle
     * Ersatzteil-Ids des Batches, Vergleich in Maps.
     */
    public static void checkEindeutigkeit(List<Lagerbestand__c> neue, Map<Id, Lagerbestand__c> oldMap) {
        Set<Id> teilIds = new Set<Id>();
        for (Lagerbestand__c r : neue) {
            if (r.Ersatzteil__c != null) teilIds.add(r.Ersatzteil__c);
        }
        if (teilIds.isEmpty()) return;

        // Bestehende Zeilen (ohne die gerade geänderten) je Key sammeln.
        Map<String, List<Lagerbestand__c>> existing = new Map<String, List<Lagerbestand__c>>();
        for (Lagerbestand__c r : [SELECT Id, Ersatzteil__c, Lagerort_Typ__c, Techniker__c
                                  FROM Lagerbestand__c
                                  WHERE Ersatzteil__c IN :teilIds]) {
            if (oldMap != null && oldMap.containsKey(r.Id)) continue; // eigene Änderung
            String key = keyOf(r.Ersatzteil__c, r.Lagerort_Typ__c, r.Techniker__c);
            List<Lagerbestand__c> l = existing.get(key);
            if (l == null) { l = new List<Lagerbestand__c>(); existing.put(key, l); }
            l.add(r);
        }
        Set<String> batchKeys = new Set<String>();
        for (Lagerbestand__c r : neue) {
            String key = keyOf(r.Ersatzteil__c, r.Lagerort_Typ__c, r.Techniker__c);
            if (batchKeys.contains(key)) {
                r.addError('Es existiert bereits ein Lagerbestand für dieses Teil an diesem Ort '
                    + '(Ersatzteil + Lagertyp + Techniker eindeutig).');
                continue;
            }
            batchKeys.add(key);
            List<Lagerbestand__c> dup = existing.get(key);
            if (dup != null && !dup.isEmpty()) {
                r.addError('Es existiert bereits ein Lagerbestand für dieses Teil an diesem Ort '
                    + '(Ersatzteil + Lagertyp + Techniker eindeutig).');
            }
        }
    }

    private static String keyOf(Id teilId, String typ, Id technikerId) {
        return String.valueOf(teilId) + '|' + String.valueOf(typ) + '|' + String.valueOf(technikerId);
    }

    /** Neue Zeilen starten bei 0 — Bestand entsteht nur über Bewegungen (AK2). */
    public static void checkMengeNullBeimAnlegen(List<Lagerbestand__c> neue) {
        for (Lagerbestand__c r : neue) {
            if (r.Menge__c != null && r.Menge__c != 0) {
                r.addError('Ein neuer Lagerbestand startet bei 0 — Bestand wird nur per Lagerbewegung '
                    + 'gebucht (AK2).');
            }
        }
    }

    /**
     * Direkt-Edit-Guard: Menge__c darf nicht per Hand geaendert werden
     * (nur Lagerbewegung / System-Schreibpfade mit suppressDirectEditGuard).
     */
    public static void checkDirectEditMenge(List<Lagerbestand__c> neue, Map<Id, Lagerbestand__c> oldMap) {
        if (LagerBestandService.suppressDirectEditGuard) return;
        for (Lagerbestand__c r : neue) {
            Lagerbestand__c old = oldMap.get(r.Id);
            if (old != null && old.Menge__c != r.Menge__c) {
                r.addError('Menge kann nur ueber eine Lagerbewegung geaendert werden '
                    + '(Fehler per Gegenbuchung korrigieren, AK2).');
            }
        }
    }

    /**
     * AK7: nach Mengenänderung einer ZL-Zeile Mindestmeldung prüfen
     * (Flag-Idempotenz, Reset bei Auffuellung). Versand an das Lager-PS.
     */
    public static void checkMindestmeldungNachher(List<Lagerbestand__c> neue, Map<Id, Lagerbestand__c> oldMap) {
        Set<Id> geaendert = new Set<Id>();
        for (Lagerbestand__c r : neue) {
            Lagerbestand__c old = oldMap.get(r.Id);
            if (old != null && old.Menge__c != r.Menge__c && r.Lagerort_Typ__c == 'Zentrallager') {
                geaendert.add(r.Ersatzteil__c);
            }
        }
        if (geaendert.isEmpty()) return;
        List<String> meldungen = LagerBestandService.checkMindestmeldung(geaendert);
        if (!meldungen.isEmpty()) {
            ErsatzteilNotify.sendToPs('SCRUM566_Lager', '[SCRUM-566] Mindestmenge unterschritten',
                String.join(meldungen, '\n'));
        }
    }
}
