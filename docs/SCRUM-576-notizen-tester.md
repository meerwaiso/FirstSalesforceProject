# SCRUM-576 Notizen (tester-agent)

## Org-Stand (gemessen 31.12.2026 via sf, Test-Org)
- Objekte Cancellation_Fee__c + Training_Fee_Policy__c vorhanden; Trigger
  BookingTrigger / CancellationFeeTrigger / TrainingFeePolicyTrigger deployt.
- PSA 4 Zeilen: SCRUM576_Fee_Management + SCRUM576_Fee_Viewer je an
  devops-agent (005WU000017tEKLYA2) + Meerwais (005WU000017tBhRYAU).
- Policy-Singleton: COUNT()=1, Id a1HWU000000B4Uv2AK, Defaults 10/3/50/100.
- Cancellation_Fee__c: 0 Zeilen (sauber). Feiertag__c: 0 Zeilen (LEER —
  fuer AC1-Feiertags-Szenario self-geseedet; CLI-User hat SCRUM550_Innendienst).
- Developer-Suite SCRUM576_CancellationFeeTest: 12 Methoden, AC-zu-Methode
  1:1 zugeordnet (grep @isTest), 13/13 Pass Run 707WU00001e2VfJ (Architect
  25231 selbst verifiziert). FLS-Negativ + Bulk + Guards + Singleton darin.

## Testplan (live, Pruefframe 25231)
- Seed: tests/e2e/scr576-e2e-seed.apex — Kurs Price 400 EUR, 7 Termine mit
  per Python gerechneten Werktag-Offsets (unabhaengige Implementierung, nicht
  zirkular zur Salesforce-Logik), 1 Feiertag H im S4-Fenster:
  S1 free (N=14>=10 -> 0), S2 half (N=7 -> 200), S3 full (Termin morgen,
  N=0 -> 400, feiertagunabhaengig), S4 holiday (10 Werktage, H davon ->
  N=9 -> 200 half — scharfer Nachweis), S5 Company+morgen (N=0 -> 0 nicht 400),
  S6 Substitution (-> 0), S7 AC2-neue-Policy (N=11: alt free, nach Policy
  10->15 half 200, Snapshot 15).
- Cancel-Skript: tests/e2e/scr576-e2e-cancel.apex — storniert S1-S6
  (Customer/Company/Substitution im selben Save wie Status=Cancelled),
  dann Policy 10->15, S7 stornieren, Policy zurueck 10, Waiver-Test
  (ohne Grund -> VR-Fehler; mit Grund -> gespeichert, Manager=CLI-User,
  Betrag NICHT null), Read-back aller Fees als JSON fuer Python-Assert.
- E2E UI: S2-Termin-Record-Page -> Related-Tab -> 'Cancellation Fees'-RL,
  Betrag 200,00 EUR sichtbar fuer Viewer-Gruppe (Ruling 25224).
- Negativ-Zugriff: SCRUM576_TesterAccessTest.cls (describe-basiert, Haus-575):
  ohne PS beide Objekte unsichtbar; Viewer: Betraege sichtbar, Policy_*/
  Waiver_Reason/Waiver_Manager NICHT, kein Create/Update; Management: alles.

## Haus-Regeln (aus Design/Dev-Notizen, uebernommen)
- MIXED_DML: Setup-DML und Non-Setup-DML duerfen IMMER nicht gemischt werden
  (beide Richtungen bewiesen) — Fixture-DML inside runAs oder @testSetup.
- MD-Child unter fremdem Parent -> INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE;
  Probe-User legt eigene Records an (Haus-574).
- Anonymous Apex: kein Date.dayOfWeek(), kein %, WITH SYSTEM_MODE vor LIMIT.
- Feiertag__c Felder: Bezeichnung__c (Text), Datum__c (Date, required).
- Fee-Amount niemals durch Waiver nullen — Waived__c steuert die Berechnung.