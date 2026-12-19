/**
 * [SCRUM-545] CreditApprovalHandler — Snapshot-Logik des Credit-Limit-Gates.
 *
 * Setzt Credit_Approved_Amount__c = Amount, wenn das Freigekennzeichen
 * Credit_Approved__c auf true wechselt (oder ein Record mit true angelegt wird).
 * Die Validation Rule Credit_Limit_Gate blockiert den Uebergang zu Closed Won,
 * wenn Amount den verfuegbaren Kredit ueberschreitet und
 *   (a) kein Kennzeichen gesetzt ist, oder
 *   (b) der Snapshot leer ist, oder
 *   (c) Amount den snapshotten Freigegebten-Betrag ueberschreitet (AC4).
 *
 * Bewusste Semantik (Design SCRUM-545, dokumentiert): Senkung des Betrags unter
 * den Snapshot entwertet die Freigabe NICHT (risikoarmer als freigegeben).
 * Re-Freigabe nach Erhoehlung = Finance setzt das Kennzeichen aus und wieder an.
 *
 * Kein SOQL, kein DML — Feld-Update auf trigger.new (before-Kontext).
 */
public without sharing class CreditApprovalHandler {

    public static void handleBeforeInsert(List<Opportunity> newRecords) {
        for (Opportunity o : newRecords) {
            if (o.Credit_Approved__c) {
                o.Credit_Approved_Amount__c = o.Amount;
            }
        }
    }

    public static void handleBeforeUpdate(List<Opportunity> newRecords,
                                          Map<Id, Opportunity> oldMap) {
        for (Opportunity o : newRecords) {
            Opportunity old = oldMap.get(o.Id);
            // Nur der Uebergang auf true snapshotet neu — ein laufend freigegebenes
            // Kennzeichen darf den Snapshot NICHT bei jeder Amount-Aenderung
            // nachziehen (das wuerde AC4 unschaedlich machen).
            if (o.Credit_Approved__c && (old == null || !old.Credit_Approved__c)) {
                o.Credit_Approved_Amount__c = o.Amount;
            }
        }
    }
}