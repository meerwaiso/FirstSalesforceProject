/**
 * [SCRUM-562] RahmenvertragStufeHandler — Trigger-Orchestrierung auf
 * Rahmenvertrag_Stufe__c (Design ADR-7/9 + Datenmodell-Guards).
 *
 * before insert/update/delete:
 *  - Parent-Lock (ADR-9): Stufe/Ausnahme eines abgelaufenden Vertrags ist
 *    gesperrt (Anlage/Aenderung/Löschung).
 *  - Werte-Guards: Stufe_Nr >= 1, Schwelle >= 0, Rabatt > 0.
 *  - Schwellen-Guard: je Vertrag nach Stufe_Nr streng aufsteigende
 *    Schwellen, keine Duplikate (Datenmodell).
 *  - Historie (ADR-7): Stufen-Zeilen werden als Bedingung getrackt
 *    (Anlage/Aenderung/Löschung mit alt → neu).
 *  - Recalc-Enqueue (ADR-4): Kunde des Vertrags.
 *
 * Bulk: pro Kontext je eine SOQL (Parent-Verträge, Schwestern-Stufen).
 */
public without sharing class RahmenvertragStufeHandler {

    public static void handleBeforeInsert(List<Rahmenvertrag_Stufe__c> newRecs) {
        Map<Id, Rahmenvertrag__c> parents = loadParents(newRecs);
        Set<Id> contractIds = new Set<Id>();
        for (Rahmenvertrag_Stufe__c s : newRecs) {
            if (s.Vertrag__c != null) { contractIds.add(s.Vertrag__c); }
        }
        Map<Id, List<Rahmenvertrag_Stufe__c>> siblings = loadSiblings(contractIds);
        List<Rahmenvertrag_Historie__c> history = new List<Rahmenvertrag_Historie__c>();
        for (Rahmenvertrag_Stufe__c s : newRecs) {
            if (!validateValue(s)) { continue; }
            String lockMsg = parentLockMessage(s.Vertrag__c, parents);
            if (lockMsg != null) { s.addError(lockMsg); continue; }
        }
        String seqMsg = sequenceMessage(newRecs, siblings, contractIds);
        if (seqMsg != null) {
            for (Rahmenvertrag_Stufe__c s : newRecs) { s.addError(seqMsg); }
            return;
        }
        for (Rahmenvertrag_Stufe__c s : newRecs) {
            history.add(buildHistory(s, 'Anlage', null));
        }
        insertHistory(history);
        enqueueFor(parents);
    }

    public static void handleBeforeUpdate(List<Rahmenvertrag_Stufe__c> newRecs,
                                          Map<Id, Rahmenvertrag_Stufe__c> oldMap) {
        Map<Id, Rahmenvertrag__c> parents = loadParents(newRecs);
        // Schwestern-Stufen je Vertrag (eine SOQL) fuer den Schwellen-Guard.
        Set<Id> contractIds = new Set<Id>();
        for (Rahmenvertrag_Stufe__c s : newRecs) {
            if (s.Vertrag__c != null) { contractIds.add(s.Vertrag__c); }
        }
        Map<Id, List<Rahmenvertrag_Stufe__c>> siblings = loadSiblings(contractIds);

        List<Rahmenvertrag_Historie__c> history = new List<Rahmenvertrag_Historie__c>();
        for (Rahmenvertrag_Stufe__c s : newRecs) {
            if (!validateValue(s)) { continue; }
            String lockMsg = parentLockMessage(s.Vertrag__c, parents);
            if (lockMsg != null) { s.addError(lockMsg); continue; }
            Rahmenvertrag_Stufe__c old = oldMap.get(s.Id);
            if (old != null) {
                history.add(buildHistory(s, 'Aenderung', describe(old)));
            }
        }
        String seqMsg = sequenceMessage(newRecs, siblings, contractIds);
        if (seqMsg != null) {
            for (Rahmenvertrag_Stufe__c s : newRecs) { s.addError(seqMsg); }
            return;
        }
        insertHistory(history);
        enqueueFor(parents);
    }

    public static void handleBeforeDelete(List<Rahmenvertrag_Stufe__c> oldRecs) {
        Map<Id, Rahmenvertrag__c> parents = loadParents(oldRecs);
        List<Rahmenvertrag_Historie__c> history = new List<Rahmenvertrag_Historie__c>();
        for (Rahmenvertrag_Stufe__c s : oldRecs) {
            String lockMsg = parentLockMessage(s.Vertrag__c, parents);
            if (lockMsg != null) { s.addError(lockMsg); continue; }
            history.add(buildHistory(s, 'Loeschung', describe(s)));
        }
        insertHistory(history);
        enqueueFor(parents);
    }

    // ---------------------------------------------------------------- Guards

    private static Boolean validateValue(Rahmenvertrag_Stufe__c s) {
        Boolean ok = true;
        if (s.Stufe_Nr__c == null || s.Stufe_Nr__c < 1) {
            s.addError('SCRUM-562: Die Stufen-Nr. muss >= 1 sein.');
            ok = false;
        }
        if (s.Schwelle_EUR__c == null || s.Schwelle_EUR__c < 0) {
            s.addError('SCRUM-562: Die Schwelle muss >= 0 EUR sein.');
            ok = false;
        }
        if (s.Rabatt_Prozent__c == null || s.Rabatt_Prozent__c <= 0) {
            s.addError('SCRUM-562: Der Rabatt muss > 0 % sein.');
            ok = false;
        }
        return ok;
    }

    /** Parent-Lock (ADR-9): Kinder eines abgelaufenden Vertrags sind gesperrt. */
    private static String parentLockMessage(Id contractId, Map<Id, Rahmenvertrag__c> parents) {
        Rahmenvertrag__c p = (contractId == null) ? null : parents.get(contractId);
        if (p != null && p.Ende_Datum__c != null && p.Ende_Datum__c < System.today()) {
            return 'SCRUM-562: The parent framework agreement has expired (' + p.Ende_Datum__c.format()
                + ') and is locked — its discount levels cannot be changed.';
        }
        return null;
    }

    /**
     * Schwellen-Guard: je Vertrag streng aufsteigende Schwellen bei
     * aufsteigender Stufe_Nr, keine Duplikate. Berechnet über die
     * konsolidierte Sicht (bestehende Schwestern — eigene Id uebersprungen,
     * weil die neue Version aus "changed" kommt — plus die geaenderten
     * Zeilen). Delete braucht keinen Guard: Entfernen erhaelt die
     * Aufsteigend-Ordnung.
     */
    private static String sequenceMessage(List<Rahmenvertrag_Stufe__c> changed,
                                          Map<Id, List<Rahmenvertrag_Stufe__c>> siblings,
                                          Set<Id> contractIds) {
        if (contractIds == null || contractIds.isEmpty()) { return null; }
        Set<Id> changedIds = new Set<Id>();
        for (Rahmenvertrag_Stufe__c s : changed) {
            changedIds.add(s.Id);
        }
        for (Id contractId : contractIds) {
            Map<Decimal, Rahmenvertrag_Stufe__c> byNr = new Map<Decimal, Rahmenvertrag_Stufe__c>();
            List<Rahmenvertrag_Stufe__c> base = siblings.containsKey(contractId)
                ? siblings.get(contractId) : new List<Rahmenvertrag_Stufe__c>();
            for (Rahmenvertrag_Stufe__c s : base) {
                if (changedIds.contains(s.Id)) { continue; }
                byNr.put(s.Stufe_Nr__c, s);
            }
            for (Rahmenvertrag_Stufe__c s : changed) {
                if (s.Vertrag__c != contractId) { continue; }
                byNr.put(s.Stufe_Nr__c, s);
            }
            // aufsteigend nach Stufe_Nr pruefen
            List<Decimal> nrs = new List<Decimal>(byNr.keySet());
            nrs.sort();
            Decimal prevSchwelle = null;
            for (Decimal nr : nrs) {
                Rahmenvertrag_Stufe__c s = byNr.get(nr);
                Decimal schwelle = (s.Schwelle_EUR__c == null) ? 0 : s.Schwelle_EUR__c;
                if (prevSchwelle != null && schwelle <= prevSchwelle) {
                    return 'SCRUM-562: discount levels must have strictly ascending thresholds '
                        + '(level ' + nr + ': ' + schwelle + ' must be greater than the previous level\'s '
                        + prevSchwelle + ').';
                }
                prevSchwelle = schwelle;
            }
        }
        return null;
    }

    // ---------------------------------------------------------------- Laden

    private static Map<Id, Rahmenvertrag__c> loadParents(List<Rahmenvertrag_Stufe__c> recs) {
        Set<Id> ids = new Set<Id>();
        for (Rahmenvertrag_Stufe__c s : recs) {
            if (s.Vertrag__c != null) { ids.add(s.Vertrag__c); }
        }
        Map<Id, Rahmenvertrag__c> result = new Map<Id, Rahmenvertrag__c>();
        if (ids.isEmpty()) { return result; }
        List<Id> idList = new List<Id>(ids);
        for (Rahmenvertrag__c v : [SELECT Id, Ende_Datum__c, Kunde__c FROM Rahmenvertrag__c
                                   WHERE Id IN :idList]) {
            result.put(v.Id, v);
        }
        return result;
    }

    private static Map<Id, List<Rahmenvertrag_Stufe__c>> loadSiblings(Set<Id> contractIds) {
        Map<Id, List<Rahmenvertrag_Stufe__c>> result = new Map<Id, List<Rahmenvertrag_Stufe__c>>();
        if (contractIds == null || contractIds.isEmpty()) { return result; }
        List<Id> idList = new List<Id>(contractIds);
        for (Rahmenvertrag_Stufe__c s : [SELECT Id, Vertrag__c, Stufe_Nr__c, Schwelle_EUR__c, Rabatt_Prozent__c
                                         FROM Rahmenvertrag_Stufe__c
                                         WHERE Vertrag__c IN :idList]) {
            if (!result.containsKey(s.Vertrag__c)) {
                result.put(s.Vertrag__c, new List<Rahmenvertrag_Stufe__c>());
            }
            result.get(s.Vertrag__c).add(s);
        }
        return result;
    }

    // ---------------------------------------------------------------- Historie / Enqueue

    private static Rahmenvertrag_Historie__c buildHistory(Rahmenvertrag_Stufe__c s, String aktion, String alt) {
        String feld = 'Stufe ' + (s.Stufe_Nr__c == null ? '?' : s.Stufe_Nr__c.toPlainString());
        String neu = (aktion == 'Loeschung') ? null : describe(s);
        return new Rahmenvertrag_Historie__c(
            Vertrag__c = s.Vertrag__c,
            Feld__c = feld,
            Alt_Wert__c = alt,
            Neu_Wert__c = neu);
    }

    private static String describe(Rahmenvertrag_Stufe__c s) {
        return 'Schwelle ' + (s.Schwelle_EUR__c == null ? '-' : s.Schwelle_EUR__c.toPlainString())
            + ' EUR / Rabatt ' + (s.Rabatt_Prozent__c == null ? '-' : s.Rabatt_Prozent__c.toPlainString()) + ' %';
    }

    private static void insertHistory(List<Rahmenvertrag_Historie__c> history) {
        if (history.isEmpty()) { return; }
        Database.insert(history, true, System.AccessLevel.SYSTEM_MODE);
    }

    private static void enqueueFor(Map<Id, Rahmenvertrag__c> parents) {
        Map<Id, Id> contractToKunde = new Map<Id, Id>();
        for (Rahmenvertrag__c v : parents.values()) {
            contractToKunde.put(v.Id, v.Kunde__c);
        }
        if (!contractToKunde.isEmpty()) {
            RahmenvertragVolumeEnqueuer.fromChildAccounts(contractToKunde);
        }
    }
}
