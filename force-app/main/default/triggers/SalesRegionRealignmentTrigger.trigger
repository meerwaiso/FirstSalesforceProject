/**
 * [SCRUM-547] Trigger auf SalesRegionRealignment__c — ein Trigger pro
 * Objekt (House-Regel). Die Logik ist eine Zuweisung, sie bleibt inline;
 * eine eigene Handler-Klasse wäre Overkill (anders als beim
 * AbsenceSyncTrigger mit Mirror-Logik).
 *
 * before update: beim Wechsel auf 'Freigegeben' wird der Freigeber
 * systemgestempelt (Released_By__c = auslösender User, Released_At__c =
 * jetzt). Der Stempel gehört in den before-Block: die Fields sind auf dem
 * frischen Record gesetzt, wenn Validierung/UI den Endstand sehen.
 *
 * FLS-Hinweis (Haus 459/505): Trigger-Kontexte laufen im USER-Modus — der
 * auslösende User braucht Edit-FLS auf Released_By__c/Released_At__c.
 * Die Freigabe ist ein Manager-Check: Das Manager-PS trägt die Felder
 * (editable=true); Maschinen-Pfade (Executor/Controller) tragen das
 * Write-PS.
 */
trigger SalesRegionRealignmentTrigger on SalesRegionRealignment__c (before update) {
    for (SalesRegionRealignment__c plan : Trigger.new) {
        SalesRegionRealignment__c oldPlan = Trigger.oldMap.get(plan.Id);
        if (oldPlan == null) {
            continue;
        }
        boolean releasedNow = oldPlan.Status__c != 'Freigegeben'
            && plan.Status__c == 'Freigegeben';
        if (releasedNow) {
            plan.Released_By__c = UserInfo.getUserId();
            plan.Released_At__c = Datetime.now();
        }
    }
}