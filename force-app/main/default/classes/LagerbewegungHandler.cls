/**
 * [SCRUM-566] Handler für LagerbewegungTrigger: Unveränderlichkeit (AK2),
 * Pflichtfeld-Check, Bewegungsanwendung + Kette (Rollup, AK4-Allokierung, AK7).
 */
public without sharing class LagerbewegungHandler {

    /** Vom VerbrauchService gesetzt: Bewegung ist Auditspur, Menge schon gebucht. */
    public static Boolean systemWrite = false;

    public static void blockiereUnverinderlich(List<Lagerbewegung__c> alt) {
        for (Lagerbewegung__c b : alt) {
            b.addError('Lagerbewegungen koennen nicht geaendert oder geloescht werden. '
                + 'Fehler per Gegenbuchung korrigieren (AK2).');
        }
    }

    public static void checkPflichtfelder(List<Lagerbewegung__c> neue) {
        for (Lagerbewegung__c b : neue) {
            if (String.isBlank(b.Grund__c)) {
                b.addError('Jede Lagerbewegung braucht einen Grund (wer, wann, wie viele, warum).');
            }
            if (b.Bestand_Von__c == null && b.Bestand_Nach__c == null) {
                b.addError('Jede Lagerbewegung braucht Quelle (Bestand_Von__c) oder Ziel (Bestand_Nach__c).');
            }
        }
    }

    public static void nachInsert(List<Lagerbewegung__c> neue) {
        if (systemWrite) return; // Auditspur-Bewegungen: Menge ist schon gebucht (VerbrauchService)

        Set<Id> teilIds = new Set<Id>();
        List<Lagerbewegung__c> zuAnwenden = new List<Lagerbewegung__c>();
        for (Lagerbewegung__c b : neue) {
            teilIds.add(b.Ersatzteil__c);
            zuAnwenden.add(b);
        }

        // Angewandt in Trigger-Reihenfolge; BestandException rolled die gesamte
        // Transaktion zurück — die Bewegung entsteht dann nicht (AK2 never-below-zero).
        for (Lagerbewegung__c b : zuAnwenden) {
            LagerBestandService.applyMovement(b);
        }

        // Rollup Letzte_Bewegung__c (AK7 12-Monats-Liste).
        LagerBestandService.rollupLetzteBewegung(teilIds);

        // AK4: Warenannahme am ZL bedient offene (unterdeckte) Reservierungen.
        Set<Id> warrenannahmeTeile = new Set<Id>();
        Decimal zukauf = 0;
        for (Lagerbewegung__c b : neue) {
            if (b.Bewegungstyp__c == 'Warenannahme' && b.Bestand_Nach__c != null) {
                warrenannahmeTeile.add(b.Ersatzteil__c);
                zukauf += b.Menge__c;
            }
        }
        if (!warrenannahmeTeile.isEmpty()) {
            List<Id> vollstaendig = ReservierungsService.allocateNachWarenannahme(warrenannahmeTeile, zukauf);
            if (!vollstaendig.isEmpty()) {
                ErsatzteilNotify.sendToPs(ReservierungsService.PS_DISPOSITION,
                    '[SCRUM-566] Einsatz hat alle Teile',
                    'Folgende Einsätze sind vollständig bedient: ' + String.join(vollstaendig, ', '));
            }
        }

        // AK7 Mindestmeldung wird vom LagerbestandTrigger (after update, Mengenänderung
        // durch applyMovement) übernommen — hier keine doppelte Prüfung.
    }
}
