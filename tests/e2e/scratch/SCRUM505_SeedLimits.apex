// SCRUM-505 org step S2 (Test-Org): initial per-stage stall limits, idempotent.
// Values: PO examples (early stage ~1 week, negotiation ~1 month) adapted to the
// measured age distribution of the 104 open deals (docs/SCRUM-505-notizen.md).
// Qualification deliberately gets NO limit: the E2E AC2 test moves a stalled
// deal into it and proves "stage without limit is not evaluated" (PO decision).
// Seeded via Apex/DML, not the Sales-Ops UI form: the only user holding
// SCRUM505_StageStallLimit is the human account, which agents cannot
// authenticate as. The trigger path is identical for API and UI DML.
Map<String, Integer> stageLimits = new Map<String, Integer>();
stageLimits.put('Prospecting', 60);
stageLimits.put('Needs Analysis', 30);
stageLimits.put('Proposal/Price Quote', 30);
stageLimits.put('Id. Decision Makers', 30);
stageLimits.put('Negotiation/Review', 30);
stageLimits.put('Value Proposition', 30);
stageLimits.put('Perception Analysis', 30);

Set<String> stagesWithLimit = new Set<String>();
for (Stage_Stall_Limit__c existing : [SELECT StageName__c FROM Stage_Stall_Limit__c]) {
    stagesWithLimit.add(existing.StageName__c);
}
List<Stage_Stall_Limit__c> missing = new List<Stage_Stall_Limit__c>();
for (String stage : stageLimits.keySet()) {
    if (!stagesWithLimit.contains(stage)) {
        missing.add(new Stage_Stall_Limit__c(StageName__c = stage, Limit_Days__c = stageLimits.get(stage)));
    }
}
if (!missing.isEmpty()) {
    insert missing;
}
System.debug('SCRUM505 S2 inserted ' + missing.size() + ' limit records, already present: ' + stagesWithLimit.size());
