// SCRUM-561 E2E-Seed (Tester) — idempotente Fixtures fuer
// tests/e2e/SCRUM-561-gutmachungs-geste.spec.ts
//
// Frische Namen pro Lauf (Prefix TEST-561-E2E-<stamp>); Sweep alter E2E-Fixtures
// zuerst (Haus 555/560). Laeuft als CLI-User devops-agent (traegt alle 4 PS,
// Trigger-Writes im User-Kontext moeglich via System-PS).
//
// Fixture-Rollen:
//   Alpha: Case + Geste 50 EUR  -> Trigger: Status 'Zugesagt' (AC1/AC2 live)
//   Beta:  Case + Geste 150 EUR -> Trigger: Status 'Freigabe ausstehend' (AC3 live)
//   Gamma: Case + 6x100 EUR (Summe 600, alle Zugesagt) + Klein-Geste 30 EUR
//          -> 'Freigabe ausstehend' despite Kleinbetrag (AC4 live)
//   Delta: Case + Geste 50 EUR, Zusagedatum gestern, Status 'Zugesagt'
//          -> ueberfaellig (AC7: ListView + Reminder-Batch)
// Readback: SCR561-E2E-SEEDED pre=... alphaGeste=... betaGeste=...
//           gammaKlein=... deltaGeste=... deltaAccount=... owner=...
List<Goodwill_Geste__c> altG = [SELECT Id FROM Goodwill_Geste__c
    WHERE Account__r.Name LIKE 'TEST-561-E2E%'];
if (!altG.isEmpty()) { delete altG; }
List<Case> altC = [SELECT Id FROM Case WHERE Account.Name LIKE 'TEST-561-E2E%'];
if (!altC.isEmpty()) { delete altC; }
List<Account> altA = [SELECT Id FROM Account WHERE Name LIKE 'TEST-561-E2E%'];
if (!altA.isEmpty()) { delete altA; }

String stamp = DateTime.now().format('yyyy-MM-dd-HHmmss');
String pre = 'TEST-561-E2E-' + stamp;

Account alpha = new Account(Name = pre + '-Alpha', BillingCity = 'Berlin');
Account beta  = new Account(Name = pre + '-Beta',  BillingCity = 'Hamburg');
Account gamma = new Account(Name = pre + '-Gamma', BillingCity = 'Muenchen');
Account delta = new Account(Name = pre + '-Delta', BillingCity = 'Koeln');
insert new List<Account>{ alpha, beta, gamma, delta }; // EIN Bulk-Insert (Haus)

Case cAlpha = new Case(Subject = 'SCR561 E2E Alpha', Origin = 'Web', Status = 'New', AccountId = alpha.Id);
Case cBeta  = new Case(Subject = 'SCR561 E2E Beta',  Origin = 'Web', Status = 'New', AccountId = beta.Id);
Case cGamma = new Case(Subject = 'SCR561 E2E Gamma', Origin = 'Web', Status = 'New', AccountId = gamma.Id);
Case cDelta = new Case(Subject = 'SCR561 E2E Delta', Origin = 'Web', Status = 'New', AccountId = delta.Id);
insert new List<Case>{ cAlpha, cBeta, cGamma, cDelta };

List<Goodwill_Geste__c> gesten = new List<Goodwill_Geste__c>();
// Alpha: 50 EUR -> Zugesagt (AC1/AC2)
gesten.add(new Goodwill_Geste__c(Case__c = cAlpha.Id, Geste_Typ__c = 'Gutschrift',
    Wert_Euro__c = 50, Grund__c = 'E561 Kulanz Alpha', Zusagedatum__c = Date.today() + 7));
// Beta: 150 EUR -> Freigabe ausstehend (AC3)
gesten.add(new Goodwill_Geste__c(Case__c = cBeta.Id, Geste_Typ__c = 'Ersatzteil',
    Wert_Euro__c = 150, Grund__c = 'E561 Servicekosten Beta', Zusagedatum__c = Date.today() + 7));
// Gamma: 6 x 100 EUR (genau 100 -> keine Freigabe Pflicht, Summe 600) —
// SEPARATER Insert, damit der Trigger die History schon in der DB sieht
// (ein Bulk-Insert wuerde die Summe im before-insert nicht sehen).
List<Goodwill_Geste__c> gammaHistory = new List<Goodwill_Geste__c>();
for (Integer i = 0; i < 6; i++) {
    gammaHistory.add(new Goodwill_Geste__c(Case__c = cGamma.Id, Geste_Typ__c = 'Gutschrift',
        Wert_Euro__c = 100, Grund__c = 'E561 history Gamma', Zusagedatum__c = Date.today() + 7));
}
insert gammaHistory;
// Klein-Geste 30 EUR bei Summe 600 -> muss 'Freigabe ausstehend' werden (AC4)
Goodwill_Geste__c gammaKleinNew = new Goodwill_Geste__c(Case__c = cGamma.Id,
    Geste_Typ__c = 'Servicebesuch', Wert_Euro__c = 30,
    Grund__c = 'E561 Klein Gamma', Zusagedatum__c = Date.today() + 7);
insert gammaKleinNew;
// Delta: ueberfaellig (AC7) — Zugesagt mit Zusagedatum gestern.
// Separater Insert nach der Gamma-History, damit die 12-Monats-Summe des
// Delta-Accounts klein bleibt (unabhaengig) und der Status 'Zugesagt'
// deterministisch bleibt (50 EUR, Summe <= 500 -> Trigger laesst zu).
gesten.add(new Goodwill_Geste__c(Case__c = cDelta.Id, Geste_Typ__c = 'Gutschrift',
    Wert_Euro__c = 50, Grund__c = 'E561 Ueberfaellig Delta',
    Zusagedatum__c = Date.today() - 1, Status__c = 'Zugesagt'));
insert gesten;

// Readbacks fuer die Spec (Live-Trigger-Verhalten, nicht nur Test-Kontext)
Goodwill_Geste__c gAlpha = [SELECT Id, Name, Status__c FROM Goodwill_Geste__c WHERE Case__c = :cAlpha.Id];
Goodwill_Geste__c gBeta  = [SELECT Id, Name, Status__c FROM Goodwill_Geste__c WHERE Case__c = :cBeta.Id];
Goodwill_Geste__c gGammaKlein = [SELECT Id, Name, Status__c FROM Goodwill_Geste__c
    WHERE Case__c = :cGamma.Id AND Grund__c = 'E561 Klein Gamma'];
Goodwill_Geste__c gDelta = [SELECT Id, Name, Status__c, Ist_Ueberfaellig__c
    FROM Goodwill_Geste__c WHERE Case__c = :cDelta.Id];

System.debug('SCR561-E2E-SEEDED pre=' + pre
    + ' alphaGeste=' + gAlpha.Id + ' alphaName=' + gAlpha.Name + ' alphaStatus=' + gAlpha.Status__c
    + ' alphaAccount=' + alpha.Id
    + ' betaGeste=' + gBeta.Id + ' betaName=' + gBeta.Name + ' betaStatus=' + gBeta.Status__c
    + ' gammaKlein=' + gGammaKlein.Id + ' gammaStatus=' + gGammaKlein.Status__c
    + ' deltaGeste=' + gDelta.Id + ' deltaName=' + gDelta.Name + ' deltaStatus=' + gDelta.Status__c
    + ' deltaUeberfaellig=' + gDelta.Ist_Ueberfaellig__c
    + ' deltaAccount=' + delta.Id
    + ' owner=' + UserInfo.getUserId());