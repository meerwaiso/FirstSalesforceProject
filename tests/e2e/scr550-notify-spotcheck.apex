// SCRUM-550 AC9-Stichprobe (Tester) — KontingentNotifyJob LIVE gegen eigene Fixtures.
//
// Architect-Scope (Kommentar 24942): "AC9-UU-Kanal stichproben". Die Logik
// deckt SCRUM550NotifyTest (10 Tests, Developer-Evidenz 24941); diese
// Stichprobe beweist, dass der Job in der LIVE-Org laueft: Kanal
// Messaging.SingleEmailMessage an den Account-Owner + einmalige Markierung
// je Schwelle (U2) + Import-Sperre (AC11).
//
// Eigener Account TEST-550-NOTIFY-Kunde — faehrt die E2E-Hauptfixtures NICHT an.
//
// Fixtures (Verbrauchsordnung = fruehester ABLAUF zuerst, ADR-4):
//   Block A:          Anfangs 10, Ablauf today+2   -> 8h-Buchung zieht von A ab
//                     (A laeuft frueher ab als B): Rest 2
//                     Fast-leer:   2 <= 20% von 10  -> Mail + Notify_Low_Stock
//                     Ablauf bald: 2 Tage <= 30    -> Mail + Notify_Ablauf
//   Block B (Import): Anfangs 100, Ablauf today+30, Aus_Altdaten_Import__c=true
//                     -> LAEUFT IN DER 30-TAGE-Schwelle, wird aber nie
//                        benachrichtigt (AC11-Sperre ueberstimmt die Schwelle)
//
// Buchungsdatum: Wochentag (Haus-Pattern EPOCH_ANCHOR + Math.mod — anon Apex
// hat KEIN dayOfWeek()), damit Faktor 1.0 gilt und A-Rest genau 2 wird.
//
// Nachweis:
//   Run 1: A low != null UND A ablauf != null (je Schwelle einmal, U2: max 2);
//          B flags bleiben null (Import).
//   Run 2: Markierungen unveraendert (Einmaligkeit).
// Readback: SCR550-NOTIFY-SPOTCHECK RUN1/RUN2 <Zeile je Block>

// --- Sweep (idempotent): Buchungen stornieren (Delete-Guard), Bloeche loeschen ---
List<Account> accL = [SELECT Id FROM Account WHERE Name = 'TEST-550-NOTIFY-Kunde' LIMIT 1];
Account acc = accL.isEmpty() ? null : accL[0];
if (acc != null) {
    List<Zeitbuchung__c> alt = [SELECT Id FROM Zeitbuchung__c
        WHERE Account__c = :acc.Id AND Storniert__c = false];
    if (!alt.isEmpty()) {
        for (Zeitbuchung__c b : alt) { b.Storniert__c = true; }
        update alt;
    }
    delete [SELECT Id FROM Stundenblock__c WHERE Account__c = :acc.Id];
    // Case NICHT loeschen: stornierte Buchungen referenzieren ihn (Restrict).
} else {
    acc = new Account(Name = 'TEST-550-NOTIFY-Kunde');
    insert acc;
}

// --- Fixture-Case (Case__c ist required; der Trigger fuellt Account__c daraus) ---
List<Case> cseL = [SELECT Id FROM Case WHERE AccountId = :acc.Id
                   AND Subject = 'TEST-550-NOTIFY-Fall' LIMIT 1];
Case cse = cseL.isEmpty() ? null : cseL[0];
if (cse == null) {
    cse = new Case(AccountId = acc.Id, Subject = 'TEST-550-NOTIFY-Fall',
                   Status = 'New', Origin = 'Web', Priority = 'Medium');
    insert cse;
}

// --- Buchungsdatum: rueckwaertz zum Wochentag (Faktor 1.0) ---
Date anchor = Date.valueOf('1970-01-01'); // Donnerstag (Haus-Pattern)
Date d = Date.today();
while (true) {
    Integer w = Math.mod(anchor.daysBetween(d), 7); // 0=Do 1=Fr 2=Sa 3=So 4=Mo 5=Di 6=Mi
    if (w != 2 && w != 3) { break; }
    d = d.addDays(-1);
}

// --- Fixtures: A (Kandidat), B (Import-Sperre) ---
insert new Stundenblock__c(Account__c = acc.Id, Anfangs_Stunden__c = 10,
                           Ablaufdatum__c = Date.today().addDays(2));
insert new Stundenblock__c(Account__c = acc.Id, Anfangs_Stunden__c = 100,
                           Ablaufdatum__c = Date.today().addDays(30),
                           Aus_Altdaten_Import__c = true);

insert new Zeitbuchung__c(Case__c = cse.Id, Buchungsdatum__c = d,
                          Dauer_Stunden__c = 8,
                          Taetigkeit__c = 'SCRUM550-AC9-Stichprobe');

// --- Synchroner Replay (der Trigger-Queueable laeuft parallel — Replay ist
//     idempotent, beide Pade rechnen auf denselben Stand) ---
KontingentService.recalcAccount(acc.Id);

// --- Notify-Job Run 1 (live: echte Mails an den Account-Owner) ---
KontingentNotifyJob job1 = new KontingentNotifyJob();
Database.QueryLocator ql = job1.start(null);
List<SObject> scope = new List<SObject>();
for (SObject s : ql) { scope.add(s); }
job1.execute(null, scope);
job1.finish(null);

List<Stundenblock__c> nach1 = [SELECT Id, Anfangs_Stunden__c, Rest_Stunden__c,
                               Ablaufdatum__c, Aus_Altdaten_Import__c,
                               Notify_Low_Stock__c, Notify_Ablauf__c
                               FROM Stundenblock__c WHERE Account__c = :acc.Id
                               ORDER BY Ablaufdatum__c];
String rb1 = '';
for (Stundenblock__c b : nach1) {
    rb1 += '{id:' + b.Id + ' anfangs:' + b.Anfangs_Stunden__c
         + ' rest:' + b.Rest_Stunden__c + ' import:' + b.Aus_Altdaten_Import__c
         + ' low:' + b.Notify_Low_Stock__c + ' ablauf:' + b.Notify_Ablauf__c + '} ';
}
System.debug('SCR550-NOTIFY-SPOTCHECK RUN1 ' + rb1);

// --- Notify-Job Run 2 (Einmaligkeit je Schwelle+Block) ---
KontingentNotifyJob job2 = new KontingentNotifyJob();
Database.QueryLocator ql2 = job2.start(null);
List<SObject> scope2 = new List<SObject>();
for (SObject s : ql2) { scope2.add(s); }
job2.execute(null, scope2);
job2.finish(null);

List<Stundenblock__c> nach2 = [SELECT Id, Notify_Low_Stock__c, Notify_Ablauf__c
                               FROM Stundenblock__c WHERE Account__c = :acc.Id
                               ORDER BY Ablaufdatum__c];
String rb2 = '';
for (Stundenblock__c b : nach2) {
    rb2 += '{id:' + b.Id + ' low:' + b.Notify_Low_Stock__c
         + ' ablauf:' + b.Notify_Ablauf__c + '} ';
}
System.debug('SCR550-NOTIFY-SPOTCHECK RUN2 ' + rb2);