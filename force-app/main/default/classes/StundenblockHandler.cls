/**
 * [SCRUM-550] StundenblockHandler — Validierung, Init (Rest/Owner) und
 * Recalc-Enqueue bei Block-Aenderungen (Design § 2.1, ADR-3).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
public without sharing class StundenblockHandler {

    /** before insert: required-Felder + Anfangs > 0. */
    public static void validateRequired(List<Stundenblock__c> newBlocks) {
        for (Stundenblock__c b : newBlocks) {
            if (b.Account__c == null) {
                b.addError('Account__c ist erforderlich.');
            }
            if (b.Anfangs_Stunden__c == null || b.Anfangs_Stunden__c <= 0) {
                b.addError('Anfangs_Stunden__c muss groesser als 0 sein.');
            }
            if (b.Ablaufdatum__c == null) {
                b.addError('Ablaufdatum__c ist erforderlich.');
            }
        }
    }

    /** before update: Anfangs-Stunden sind nach Insert unveraenderlich.
     *  WICHTIG (gemessen, Validate 0AfWU00000e959V0AQ / NotifyTest): bei
     *  Partial-Updates (sObject mit nur Id + Zielfeld) ist das Feld im
     *  BEFORE-Trigger null — der naive Vergleich null != DB-Wert fired
     *  addError und laesst Engine-/Test-Updates (allOrNone=false) STILL
     *  scheitern. Nur vergleichen, wenn der Wert im Update gesetzt ist. */
    public static void guardAnfangsImmutable(List<Stundenblock__c> newBlocks,
                                             Map<Id, Stundenblock__c> oldMap) {
        for (Stundenblock__c b : newBlocks) {
            Stundenblock__c old = oldMap.get(b.Id);
            if (old != null && b.Anfangs_Stunden__c != null
                && b.Anfangs_Stunden__c != old.Anfangs_Stunden__c) {
                b.addError('Anfangs_Stunden__c kann nach dem Anlegen nicht '
                    + 'geaendert werden (Korrektur ueber neuen Block).');
            }
        }
    }

    /**
     * after insert: Rest_Stunden__c = Anfangs_Stunden__c,
     * OwnerId = Account.OwnerId (ein Account-Query fuer alle Blocks).
     * SYSTEM_MODE-DML: Die Service-Felder sind in allen PS editable=false
     * (ADR-1) — User-Kontext wuerde scheitern.
     */
    public static void initRestAndOwner(List<Stundenblock__c> newBlocks) {
        Set<Id> accountIds = new Set<Id>();
        for (Stundenblock__c b : newBlocks) {
            if (b.Account__c != null) {
                accountIds.add(b.Account__c);
            }
        }
        Map<Id, Id> accountOwner = new Map<Id, Id>();
        if (!accountIds.isEmpty()) {
            for (Account a : [SELECT Id, OwnerId FROM Account
                              WHERE Id IN :accountIds WITH SYSTEM_MODE]) {
                accountOwner.put(a.Id, a.OwnerId);
            }
        }
        List<Stundenblock__c> updates = new List<Stundenblock__c>();
        for (Stundenblock__c b : newBlocks) {
            Stundenblock__c upd = new Stundenblock__c(Id = b.Id);
            Boolean dirty = false;
            if (b.Anfangs_Stunden__c != null
                && (b.Rest_Stunden__c == null
                    || b.Rest_Stunden__c.setScale(2)
                       != b.Anfangs_Stunden__c.setScale(2))) {
                upd.Rest_Stunden__c = b.Anfangs_Stunden__c;
                dirty = true;
            }
            Id accOwner = accountOwner.get(b.Account__c);
            if (accOwner != null && b.OwnerId != accOwner) {
                upd.OwnerId = accOwner;
                dirty = true;
            }
            if (dirty) {
                updates.add(upd);
            }
        }
        if (!updates.isEmpty()) {
            Database.update(updates, false, AccessLevel.SYSTEM_MODE);
        }
        // KEIN recalcMany hier (gemessen 22.12., Probe TmpProbe550 /
        // Validate 0AfWU00000e9alB0AQ): ein frischer Block hat keine
        // Buchungen — sein Rest ist per Definition Anfangs (oben gesetzt).
        // Ein Queueable-Recalc würde beim naechsten Test.stopTest() das
        // Voll-Replay ausloesen, das bei ANFANGS startet (KontingentService
        // Schritt 5) und manuell gesetzte Reste (Tests, Corrections)
        // stillueberschreibt. Buchungsgetriebene Replays laufen ueber
        // den Zeitbuchung-Trigger (ZeitbuchungHandler -> recalcMany).
    }

    /**
     * after update: Recalc nur bei relevanter Feld-Aenderung
     * (Account__c, Ablaufdatum__c, Konzern_Erlaubnis__c). Engine-Felder
     * (Rest_Stunden__c, Notify_*) sind NICHT relevant — die Engine
     * schreibt sie im selben/naechsten Transaction und ein Reflex wuerde
     * rekursiv (Rekursionsschluss per Feldrelevance, Memory 530).
     */
    public static void enqueueRecalcOnBlockChange(
        List<Stundenblock__c> newBlocks, Map<Id, Stundenblock__c> oldMap) {
        Set<Id> accountIds = new Set<Id>();
        for (Stundenblock__c b : newBlocks) {
            Stundenblock__c old = oldMap.get(b.Id);
            if (old == null) {
                continue;
            }
            Boolean relevant = b.Account__c != old.Account__c
                || b.Ablaufdatum__c != old.Ablaufdatum__c
                || b.Konzern_Erlaubnis__c != old.Konzern_Erlaubnis__c;
            if (relevant) {
                if (old.Account__c != null) {
                    accountIds.add(old.Account__c);
                }
                if (b.Account__c != null) {
                    accountIds.add(b.Account__c);
                }
            }
        }
        KontingentService.recalcMany(accountIds);
    }
}