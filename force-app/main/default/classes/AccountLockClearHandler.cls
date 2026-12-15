/**
 * AccountLockClearHandler — Trigger handler fur das automatische Leeren
 * des Sperrgrundes (Account.Lock_Reason__c) beim Aufheben der Sperre,
 * SCRUM-384. SCRUM-381-Muster 1:1.
 *
 * Verhalten:
 *   Jeder Account, dessen Is_Locked__c sich von TRUE auf FALSE andert,
 *   bekommt Lock_Reason__c auf null gesetzt (AC4).
 *
 * Interaktion mit ValRule LockReason_PflichtBeiGesperrt:
 *   Die ValRule wird auf dem ENDSTAND ausgewertet (nach Before-Update).
 *   In derselben Transaktion ist Is_Locked__c schon FALSE, das Gate
 *   ist inaktiv — kein falsch-positiver Block (SCRUM-381-ADR-2).
 *
 * Bulk: 0 SOQL, 1 Zuweisung pro geandertem Record.
 *
 * SCRUM-530 (Fix): Das transaktionsweite Boolean hasFired wurde von JEDEM
 * before-update-Firing verbraucht — auch ohne Transition. Ein verschachteltes
 * Account-Update ohne Lock-Wechsel (z. B. der SCRUM-529-Scoring-Write nach
 * dem Insert) setzte damit das Flag, und das echte Unlock-Update derselben
 * Transaktion wurde uebersprungen: Lock_Reason__c blieb stehen, AC4 fiel in
 * der Prod-Voll-Validierung (SCRUM384AccountLockTest.test_AC4).
 * Der Handler schreibt reines In-Memory-Feld — kein DML, keine Rekursion.
 * Das Safety-Net wird jetzt PER ACCOUNT gefuehrt (Set<Id>): jeder Account
 * wird pro Transaktion genau einmal geleert; ein fremdes Firing ohne
 * Transition konsumiert keinen Clear mehr.
 */
public with sharing class AccountLockClearHandler {
    @testVisible
    private static Set<Id> clearedIds = new Set<Id>();

    public static void handleBeforeUpdate(List<Account> newAccounts, Map<Id, Account> oldMap) {
        for (Account acct : newAccounts) {
            if (clearedIds.contains(acct.Id)) {
                continue; // Pro Account genau ein Clear pro Transaktion (Idempotenz-Safety-Net).
            }
            Account oldAcct = oldMap.get(acct.Id);
            if (oldAcct != null && oldAcct.Is_Locked__c && !acct.Is_Locked__c) {
                acct.Lock_Reason__c = null;
                clearedIds.add(acct.Id);
            }
        }
    }
}
