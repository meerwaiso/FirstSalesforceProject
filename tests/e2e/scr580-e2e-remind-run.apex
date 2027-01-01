// SCRUM-580 LAUF (Tester) -- Batch manuell (Scheduler nicht gescheduled,
// Release-Org-Step) + Controller-Live (3 Pfade) + Scoping.
// REIHENFOLGE KRITISCH: getOverview(A) VOR dem R-H-Wechsel, danach
// Wechsel, danach A (R-H raus) und B (R-H drin).
Id cliUser = UserInfo.getUserId();
Account a = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1];
Account b = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma B' LIMIT 1];

Id hId = [SELECT Id, AccountId FROM Contact WHERE LastName = 'Scr580H' LIMIT 1].Id;

// --- FeedItem-Stand VOR (Empfaenger = Account-Owner A = CLI) ---
Integer feedVor = [SELECT COUNT() FROM FeedItem WHERE ParentId = :cliUser];
System.debug('580_FEED_VOR|' + feedVor);

// --- Uebersicht VOR dem Wechsel (Owner-Pfad: CLI = A-Owner) ---
QualificationOverviewController.Overview ovVor =
    QualificationOverviewController.getOverview(a.Id);
System.debug('580_OV_VOR|status=' + ovVor.status + '|Zeilen=' + ovVor.models.size());
for (QualificationOverviewController.ModelRow m : ovVor.models) {
    System.debug('580_OV_VOR_MODell|' + m.modelName + '|head=' + m.headcount + '|gap=' + m.gapFlag);
}

// --- Scoping: R-H von A nach B ---
if (hId != null && b.Id != null) {
    Contact hrec = [SELECT Id, AccountId FROM Contact WHERE Id = :hId];
    if (hrec.AccountId != b.Id) {
        hrec.AccountId = b.Id;
        update hrec;
        System.debug('580_H_NACH_B|gesetzt');
    } else {
        System.debug('580_H_NACH_B|schon');
    }
}

// --- Uebersichten NACH dem Wechsel ---
QualificationOverviewController.Overview ovA =
    QualificationOverviewController.getOverview(a.Id);
System.debug('580_OV_NACH_A|status=' + ovA.status + '|Zeilen=' + ovA.models.size());
for (QualificationOverviewController.ModelRow m : ovA.models) {
    System.debug('580_OV_NACH_A_MODell|' + m.modelName + '|head=' + m.headcount + '|gap=' + m.gapFlag);
}
QualificationOverviewController.Overview ovB =
    QualificationOverviewController.getOverview(b.Id);
System.debug('580_OV_B|status=' + ovB.status + '|Zeilen=' + ovB.models.size());
for (QualificationOverviewController.ModelRow m : ovB.models) {
    System.debug('580_OV_B_MODell|' + m.modelName + '|head=' + m.headcount + '|gap=' + m.gapFlag);
}

// --- FLS-Pfade (Personas aus scr580-e2e-personas.apex) ---
User neg = [SELECT Id FROM User WHERE LastName = 'Res580Tneg' LIMIT 1];
User pvi = [SELECT Id FROM User WHERE LastName = 'Res580Tpvi' LIMIT 1];
QualificationOverviewController.Overview ovNeg = null;
QualificationOverviewController.Overview ovPvi = null;
System.runAs(neg) {
    ovNeg = QualificationOverviewController.getOverview(a.Id);
}
System.runAs(pvi) {
    ovPvi = QualificationOverviewController.getOverview(a.Id);
}
System.debug('580_OV_NEG|status=' + ovNeg.status);
System.debug('580_OV_PVI|status=' + ovPvi.status + '|Zeilen=' + ovPvi.models.size());

// --- Batch manuell ---
Database.executeBatch(new QualificationExpirationBatch());
System.debug('BATCH580_ENQUEUED');
System.debug('DONE580_LAUF_TEIL1');