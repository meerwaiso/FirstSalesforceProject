// SCRUM-506 — Prod Org-Setup S2: den Decision-Maker-Regel-Record anlegen.
// Singleton (Guard per Apex-addError im Service): darf genau EINEN Record geben.
// Vorher read-back: existiert bereits ein Record, wird NICHT nochmals inserted.
// Werte wie in Test-Org validiert (Tester, Kommentar 24322): Schwellwert 250000,
// Start-Stage 'Negotiation/Review'. Der After-Trigger DecisionMakerRuleTrigger
// recomputed alle offenen Opportunities in derselben Transaktion (AC5).
List<Decision_Maker_Rule__c> existing = [SELECT Id, Amount_Threshold__c, Start_Stage__c FROM Decision_Maker_Rule__c];
System.debug('S2 PRE-COUNT=' + existing.size());
for (Decision_Maker_Rule__c r : existing) {
    System.debug('S2 PRE-EXISTING id=' + r.Id + ' threshold=' + r.Amount_Threshold__c + ' stage=' + r.Start_Stage__c);
}
if (existing.isEmpty()) {
    insert new Decision_Maker_Rule__c(
        Amount_Threshold__c = 250000,
        Start_Stage__c = 'Negotiation/Review'
    );
    System.debug('S2 INSERTED=1');
} else {
    System.debug('S2 SKIPPED=already ' + existing.size() + ' record(s) present — singleton guard');
}
List<Decision_Maker_Rule__c> after = [SELECT Id, Amount_Threshold__c, Start_Stage__c FROM Decision_Maker_Rule__c];
System.debug('S2 POST-COUNT=' + after.size());
for (Decision_Maker_Rule__c r : after) {
    System.debug('S2 POST id=' + r.Id + ' threshold=' + r.Amount_Threshold__c + ' stage=' + r.Start_Stage__c);
}