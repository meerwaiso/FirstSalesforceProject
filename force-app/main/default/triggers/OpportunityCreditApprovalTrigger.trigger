/**
 * [SCRUM-545] OpportunityCreditApprovalTrigger — Credit-Limit-Freigabe-Snapshot.
 *
 * before insert/update: wechselt Credit_Approved__c auf true (oder wird der Record
 * mit true angelegt), snapshotet der Handler den aktuellen Amount nach
 * Credit_Approved_Amount__c. Die Validation Rule Credit_Limit_Gate vergleicht
 * Amount gegen diesen Snapshot (AC4: Erhoehlung nach Freigabe invalidiert sie,
 * bis Finance neu freigibt — Flag aus und wieder an).
 *
 * Kein SOQL, kein zweiter DML-Pfad (Feld-Update auf trigger.new) — keine
 * Mixed-DML-Problemmatik, keine Governor-Limit-Risiken (Design SCRUM-545).
 *
 * Haus 459/505: Trigger-DML laeuft im FLS-Modus des agierenden Users. Der
 * schreibende Pfad ist allein "Finance setzt das Kennzeichen"; das Finance-PS
 * SCRUM545_Finance_Credit Traegt deshalb Edit auf Credit_Approved_Amount__c.
 * Sales kann das Kennzeichen nicht aendern (FLS read-only) — der Trigger
 * laeuft fuer Sales nie in den Schreibpfad.
 */
trigger OpportunityCreditApprovalTrigger on Opportunity (before insert, before update) {
    if (Trigger.isBefore && Trigger.isInsert) {
        CreditApprovalHandler.handleBeforeInsert(Trigger.new);
    } else if (Trigger.isBefore && Trigger.isUpdate) {
        CreditApprovalHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
}