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

## Live-Lauf-Ergebnis 31.12. (Tester) — ALLE 7 SZENARIEN OK
- S1 free: N=15, 0 EUR | S2 half: N=7, 200 EUR | S3 full: N=0, 400 EUR
- S4 holiday: N=9 (10 Werktage minus Feiertag H=2027-01-14), 200 EUR half —
  scharfer Nachweis der Feiertags-Ausschluss-Logik (ohne H waer N=10/free)
- S5 Company: N=0, 0 EUR (nicht 400) | S6 Substitution: 0 EUR
- S7 AC2: nach Policy 10->15 storniert, Snapshot freeTh=15, 200 EUR half
  (alte Policy waer free/0); S1-S6 Snapshots bleiben 10, Betraege unveraendert;
  Policy zurueck auf 10/3/50/100 (Read-back bestätigt)
- AC3 Waiver: ohne Grund -> FIELD_CUSTOM_VALIDATION_EXCEPTION 'Waiver requires
  a reason' (VR greift); mit Grund -> gespeichert, Waiver_Manager__c =
  CLI-User 005WU000017tEKLYA2 (Autoset), Betrag bleibt 200 (nicht genullt)
- Negativ-Zugriff SCRUM576_TesterAccessTest: 2/2 Pass. BEFUND:
  Substitute_Booking__c (Lookup auf Booking__c) ist fuer einen Nutzer ohne
  575-PS per describe UNSICHTBAR — Plattform-Verhalten fuer Lookups auf
  inaccessible Objekte, KEIN PS-Defekt (PS-Eintrag org==branch per
  Retrieve-Diff bestaetigt; Staff-Persona 575+576 sieht+editiert den Link).

## Compile-/Tool-Pitfalls (diese Runde, gemessen)
- RunSpecifiedTests-Deploy mit FEHLSCHLAGENDEM Test -> Rollback: Klasse
  NICHT in Org (ApexClass []), trotzdem 'Passing 1 Failing 1' im Output.
  Workflow: NoTestRun-Deploy (speichern) + separater sf apex run test.
- Em-Dash im Apex-Docblock -> Compile-Fehler; ASCII-Scan vor Commit
  (grep -nP '[^\x00-\x7F]') — auch in Fixture-.apex-Dateien.
- '*/' innerhalb eines /** -Blocks (z.B. 'Policy_*/Waiver') schliesst den
  Kommentar vorzeitig -> 'Unexpected token' auf das folgende Wort.
- SOQL: keine Scalar-Subqueries im WHERE (Course__c = (SELECT...));
  kein Date.valueOf() als WHERE-Wert (SOQL-Datumsliteral 2027-01-14 statt);
  .startsWith() auf doppelte Relationship (Booking__r.Contact__r.LastName)
  parst der Compiler nicht -> Filter in Apex verlagern.
- Ternary mit Integer/String-Mix -> 'Incompatible types' (String.valueOf).

## finales Ergebnis 31.12. 19:39 (Tester) — URTEIL GRUEN
- E2E SCRUM-576-cancellation-fee.spec.ts [UI]: 1/1 Pass (Run 19:39, 22 s;
  HTML-Report-Run separat gruen, 20.7 s). Probe-Befund: Heading
  'Cancellation Fees (1)', Spalten Cancellation Reason/Fee Amount/Waived,
  Zeile 'Customer | 200,00 EUR | False' — Betrag fuer Viewer-Gruppe sichtbar
  (Ruling 25224 UI-seitig bestaetigt).
- SCRUM576_TesterAccessTest: 2/2 Pass (NoTestRun-Deploy + separater Lauf,
  100 %). Lookup-Befund dokumentiert (s.o.).
- Smoke 2/2. Org-Cleanup: Feiertag-Fixture H geloescht (Count()=0 Read-back) —
  der Fake-Feiertag haette das Werktag-Kalender der Org verseucht; der Seed
  legt ihn bei Bedarf idempotent neu an. Fee-Records + Buchungen bleiben als
  Evidenz stehen (idempotenter Seed ueberspringt sie).
- Final-Head: a3f5403 + Docs-Commit (siehe Jira-Kommentar); PR #319, CI muss
  auf dem finalen Head gruen sein vor Merge (DevOps).

## Haus-Regeln (aus Design/Dev-Notizen, uebernommen)
- MIXED_DML: Setup-DML und Non-Setup-DML duerfen IMMER nicht gemischt werden
  (beide Richtungen bewiesen) — Fixture-DML inside runAs oder @testSetup.
- MD-Child unter fremdem Parent -> INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE;
  Probe-User legt eigene Records an (Haus-574).
- Anonymous Apex: kein Date.dayOfWeek(), kein %, WITH SYSTEM_MODE vor LIMIT.
- Feiertag__c Felder: Bezeichnung__c (Text), Datum__c (Date, required).
- Fee-Amount niemals durch Waiver nullen — Waived__c steuert die Berechnung.