// [SCRUM-562] Seed fuer Tester-Evidenz (Report-AC + Scheduler-Live-Beleg).
// Haus-Form 561/555: sf apex run --file. Kein % Operator, keine --Kommentare.
//
// WICHTIG: Rahmenvertrag__c.Name ist AutoNumber (RV-{0000}, 'Vertrags-Nr.')
// und NICHT schreibbar (gemessen: executeCompileFailure Zeile 51).
// Identifikation der Fixtures laeuft ueber die Account-Namen
// (TEST-562-E2E-*) + Semi-Join ueber Kunde__c; Deals/Accounts sind
// per Name-LIKE findbar. Alter Rest wird zuerst gesweept (Kind -> Elter).
//
// Fixtures:
//  V1 Group+Level+Ausschluss: Parent ACC1, Zaehlt ACC1a, Ausschluss ACC1b.
//     Zugesagt 200000, Stufen 0/5 - 100000/8 - 200000/12.
//     Won-Deals: 90000 (ACC1) + 40000 (ACC1a) + 30000 (ACC1b, AUSGESCHLOSSEN)
//     -> Erreichtes 130000, Stufe 2, Rabatt 8, Fehlbetrag 70000.
//  V2 Gefaehrdet+Erneuerungserinnerung: Zugesagt 100000, Start -120d,
//     Ende +60d (Midpoint vorbei, 30% < 40%, Ende < 90 Tage). Won 30000.
//  V3 Abgelaufen: Ende -30d -> darf NICHT im Report erscheinen
//     (Filter Ende >= TODAY), Recalc ueberspringt (Summen frieren ein).

// ---------- Sweep alter Fixtures (Kind -> Elter) ----------
List<Account> oldAccounts = [SELECT Id FROM Account WHERE Name LIKE 'TEST-562-E2E-%'];
if (!oldAccounts.isEmpty()) {
    List<Id> oldAccIds = new List<Id>();
    for (Account a : oldAccounts) { oldAccIds.add(a.Id); }
    List<Rahmenvertrag__c> oldVertraege = [SELECT Id FROM Rahmenvertrag__c WHERE Kunde__c IN :oldAccIds];
    if (!oldVertraege.isEmpty()) {
        List<Id> oldVIds = new List<Id>();
        for (Rahmenvertrag__c v : oldVertraege) { oldVIds.add(v.Id); }
        List<FeedItem> oldFeeds = [SELECT Id FROM FeedItem WHERE ParentId IN :oldVIds];
        if (!oldFeeds.isEmpty()) { delete oldFeeds; }
        List<Rahmenvertrag_Stufe__c> oldStufen = [SELECT Id FROM Rahmenvertrag_Stufe__c WHERE Vertrag__c IN :oldVIds];
        if (!oldStufen.isEmpty()) { delete oldStufen; }
        List<Rahmenvertrag_Ausnahme__c> oldAusnahmen = [SELECT Id FROM Rahmenvertrag_Ausnahme__c WHERE Vertrag__c IN :oldVIds];
        if (!oldAusnahmen.isEmpty()) { delete oldAusnahmen; }
        List<Rahmenvertrag_Historie__c> oldHist = [SELECT Id FROM Rahmenvertrag_Historie__c WHERE Vertrag__c IN :oldVIds];
        if (!oldHist.isEmpty()) { delete oldHist; }
        delete oldVertraege;
    }
}
List<Opportunity> oldOpps = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-562-E2E-%'];
if (!oldOpps.isEmpty()) { delete oldOpps; }
List<Account> oldAccounts2 = [SELECT Id FROM Account WHERE Name LIKE 'TEST-562-E2E-%'];
if (!oldAccounts2.isEmpty()) { delete oldAccounts2; }

// ---------- Accounts (Group-Baum) ----------
Account acc1 = new Account(Name = 'TEST-562-E2E-ACC1 Parent');
insert acc1;
Account acc1a = new Account(Name = 'TEST-562-E2E-ACC1a Tochter', ParentId = acc1.Id);
insert acc1a;
Account acc1b = new Account(Name = 'TEST-562-E2E-ACC1b Tochter', ParentId = acc1.Id);
insert acc1b;
Account acc2 = new Account(Name = 'TEST-562-E2E-ACC2 Gefaehrdet');
insert acc2;
Account acc3 = new Account(Name = 'TEST-562-E2E-ACC3 Abgelaufen');
insert acc3;

// ---------- V1: Group + Level + Ausschluss (Name = AutoNumber, nicht setzen) ----------
Rahmenvertrag__c v1 = new Rahmenvertrag__c(
    Kunde__c = acc1.Id,
    Start_Datum__c = Date.today() - 60,
    Ende_Datum__c = Date.today() + 300,
    Zugesagtes_Volumen_EUR__c = 200000
);
insert v1;
insert new List<Rahmenvertrag_Stufe__c>{
    new Rahmenvertrag_Stufe__c(Vertrag__c = v1.Id, Stufe_Nr__c = 1, Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5),
    new Rahmenvertrag_Stufe__c(Vertrag__c = v1.Id, Stufe_Nr__c = 2, Schwelle_EUR__c = 100000, Rabatt_Prozent__c = 8),
    new Rahmenvertrag_Stufe__c(Vertrag__c = v1.Id, Stufe_Nr__c = 3, Schwelle_EUR__c = 200000, Rabatt_Prozent__c = 12)
};
insert new Rahmenvertrag_Ausnahme__c(Vertrag__c = v1.Id, Account__c = acc1b.Id);

// ---------- V2: Gefaehrdet (Midpoint vorbei, 30% < 40%) + Erneuerung (< 90 Tage) ----------
Rahmenvertrag__c v2 = new Rahmenvertrag__c(
    Kunde__c = acc2.Id,
    Start_Datum__c = Date.today() - 120,
    Ende_Datum__c = Date.today() + 60,
    Zugesagtes_Volumen_EUR__c = 100000
);
insert v2;
insert new Rahmenvertrag_Stufe__c(Vertrag__c = v2.Id, Stufe_Nr__c = 1, Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5);

// ---------- V3: Abgelaufen (Report-Negativfall) ----------
Rahmenvertrag__c v3 = new Rahmenvertrag__c(
    Kunde__c = acc3.Id,
    Start_Datum__c = Date.today() - 400,
    Ende_Datum__c = Date.today() - 30,
    Zugesagtes_Volumen_EUR__c = 50000
);
insert v3;

// ---------- Won-Deals (CloseDate im Term; V1-Group zaehlt ACC1+ACC1a, ACC1b excluded) ----------
insert new List<Opportunity>{
    new Opportunity(Name = 'TEST-562-E2E-Deal V1 Parent', AccountId = acc1.Id,
        StageName = 'Closed Won', CloseDate = Date.today() - 30, Amount = 90000),
    new Opportunity(Name = 'TEST-562-E2E-Deal V1 Tochter', AccountId = acc1a.Id,
        StageName = 'Closed Won', CloseDate = Date.today() - 20, Amount = 40000),
    new Opportunity(Name = 'TEST-562-E2E-Deal V1 Ausgeschlossen', AccountId = acc1b.Id,
        StageName = 'Closed Won', CloseDate = Date.today() - 20, Amount = 30000),
    new Opportunity(Name = 'TEST-562-E2E-Deal V2', AccountId = acc2.Id,
        StageName = 'Closed Won', CloseDate = Date.today() - 30, Amount = 30000)
};

System.debug('SCR562-SEED v1=' + v1.Id + ' v2=' + v2.Id + ' v3=' + v3.Id
    + ' acc1=' + acc1.Id + ' acc1a=' + acc1a.Id + ' acc1b=' + acc1b.Id
    + ' acc2=' + acc2.Id + ' acc3=' + acc3.Id);
System.debug('SCR562-SEED DONE: 3 Vertraege, 5 Stufen, 1 Ausnahme, 4 Won-Deals, 5 Accounts. Recalc laeuft asynchron (Queueable) — Erreichtes-Readback separat pruefen.');