/**
 * [SCRUM-560] AccountVisitInfoTrigger — Account: Besuchsinformation
 * (Anmeldepflicht + Ansprechpartner, Schutzausrüstung, Ankunftshinweis)
 * mit automatischem Änderungsnachweis.
 *
 * Delegation an AccountVisitInfoHandler (Haus-Shape AccountLockGuard/
 * AccountLockClearHandler). Before insert/update, eine Schleife, null SOQL,
 * kein DML (Governor-Limits, Design §7).
 */
trigger AccountVisitInfoTrigger on Account (before insert, before update) {
    AccountVisitInfoHandler.handle(Trigger.new,
        Trigger.isUpdate ? Trigger.oldMap : null);
}