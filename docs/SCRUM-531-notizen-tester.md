# SCRUM-531 — Tester-Notizen (Marketing Consent on Contact)

## Stand Ticket (2026-12-15)
- Architect APPROVED PR #262 (Head eaa5efb, alle 5 CI-Checks grün), Ticket "Testen", Assignee tester-agent (read back).
- Worktree: ../wt-SCRUM-531 auf feature/SCRUM-531-marketing-consent; node_modules symlink aus Shared Checkout.
- Test-Focus (Kommentar 24636): AC7 Report-E2E, AC8 Negative-Access, AC3 Expiry-Nachweis per Fixture.

## Org-Fakten (gemessen 2026-12-15, Test-Org, sf data query)
- 696 Contacts; 692 = Keine_Einwilligung (Backfill); 4 blank = SCRUM-453-Legacy-Fixtures
  (V453 Fixture A1/A2/B1/B2, NewsletterConsent__c=true, ConsentDate__c=2026-06-30) — Veto-Fenster, NICHT ANTAsten.
- 0 Records mit Status=Einwilligung_erteilt; 0 mit Gate MarketingConsent_Expiring_30D__c=TRUE (Baseline AC7).
- PS-Zuweisungen (PermissionSetAssignment): devops-agent@cline.test (CLI-User, Id 005WU000017tEKLYA2, Name 'devops-agent') = Read+Write+System; meerwais.osmani@resourceful-bear-6f1u4j.com (Id 005WU000017tBhRYAU) = Read+Write.
- FlexiPage fuer Contact (EntityDefinitionId 000000000000000AAA, Tooling): 0 Stueck → Lightning-Details-Tab rendert Classic-Layout (Haus 4b, wie SCRUM-529 bei Account).
- Batch geschedult taeglich 02:00 (CronTrigger 08eWU00000wyjiW).
- Report Id 00OWU00000SFnRh2AL (Marketing_Konsent_Ablauf_30_Tage, Ordner Marketing).

## Felder / Picklist-API-Namen
- MarketingConsentStatus__c: Keine_Einwilligung | Einwilligung_erteilt | Einwilligung_widerrufen | Einwilligung_abgelaufen (Default Keine_Einwilligung)
- MarketingConsentSource__c: Web_Formular | Veranstaltung | Telefonat | Schriftlich | Legacy_Uebernahme
- MarketingConsentDate__c (Date); MarketingConsentExpiresOn__c (Formel = Datum+24Mon); MarketingConsent_Expiring_30D__c (Formel-Checkbox-Gate: 0 <= ExpiresOn-TODAY <= 30)
- Log-Objekt MarketingConsentLog__c: Contact__c (Lookup, SetNull), Old_Status__c, New_Status__c, Change_Type__c (Manuell/Automatisch)

## Test-Plan
- Apex (eigenstaendig laufen lassen, RunSpecifiedTests): SCRUM531MarketingConsentTest (VR/Trigger/Audit/Widerrufsschutz), SCRUM531MarketingConsentExpiryTest (AC3/AC4), SCRUM531MarketingConsentFlsTest (AC8 T1 runAs), SCRUM531MarketingConsentGoLiveTest (AC1 Backfill + migrateLegacy-Rollback). Developer-Behauptung: 15/15, 100 %, Run 707WU00001aiHFS.
- E2E-Spec tests/e2e/SCRUM-531.spec.ts (Muster SCRUM-529): AC7 Report-Grid (Fixtures im Spec angelegt + nach Sweep, Datum zur Laufzeit berechnet), AC1/AC9 Record-Page (Felder im Details-Tab sichtbar), AC8 positiv (Felder fuer PS-User sichtbar).
- NICHT deckbar (Grund reported): AC8 UI-Negativ — kein drittes License (2/2), kein Read-only-User existiert → Apex runAs ist der Negativ-Beleg (Haus-Default). FlexiPage-Platzierung + Report-/Ordner-Sharing = ausstehende DevOps-Org-Steps (getrennt rapportieren, keine Defects).

## Fixture-Logik AC7 (Gate: 0 <= ExpiresOn - TODAY <= 30; VR: erteilt verlangt Datum+Quelle, kein Zukunftsdatum)
- F1 Gate-true, CLI-User-Owner: Datum = heute+15d - 24Mon → muss im Report erscheinen.
- F2 Gate-true, Owner = Meerwais (005WU000017tBhRYAU) → Owner-Gruppe + Org-Scope-Beweis.
- F3 Gate-false frische Einwilligung: Datum = heute-22Mon → ExpiresOn ~heute+2Mon (>30d) → darf NICHT erscheinen.
- F4 Gate-true ABER Status Widerruf: Datum = heute+15d - 24Mon, Status Einwilligung_widerrufen → darf NICHT erscheinen (Statusfilter-Beweis).
- Erwartetes Report-Total = Baseline-Gate-true-erteilt (heute 0, dynamisch messen) + 2.
- Sweep nach Run: Log-Zeilen der Fixtures (Contact__c IN ids) dann Contacts loeschen; sonst leak pro Run (SCRUM-497-Lehre).

## Regeln / Fallen
- MarketingConsentGoLive.migrateLegacy() NICHT ausfuehren (Veto-Fenster offen, 24631).
- Batch 02:00 kippt erteilt+altes Datum → abgelaufen: Fixtures mit Vergangenheitsdatum nur innerhalb des Runs leben lassen (sofort sweepen).
- networkidle verboten; "Total Records" erst bei STABILITAET asserten (2 Reads 4 s auseinander — SCRUM-529 missgemessener Zwischenwert 318 vs 321).
- HTML-Report: test-report/index.html nach Shared-Checkout test-report/index-SCRUM-531.html kopieren, dann attachen (Worktree-Pfad wird abgelehnt — MCP-Allowlist).
- sf data query: COUNT() ohne Alias, Wert in result.totalSize (records leer).

## Ergebnis (Tester-Run 2026-12-15 ~19:30)
- **Apex 15/15 GREEN — Run 707WU00001aj9gd.** CLI-JSON lieferte nur testRunId (Streaming-Timeout);
  Ergebnis via Tooling `ApexTestResult WHERE AsyncApexJobId=<runId>` ausgelesen. ACHTUNG: dort gibt es
  kein Feld `TestMethodName` — nutze Outcome/Message/ApexClassId. Verteilung: ConsentTest 6/6,
  ExpiryTest 3/3, FlsTest 4/4, GoLiveTest 2/2.
- **E2E tests/e2e/SCRUM-531.spec.ts (Commit ef0930a): 2 passed, 1 skipped, 0 failed.**
  Skip = AC7-Daten-Test mit explizitem Org-Storage-Grund. Smoke vorab 2/2.
  HTML-Report: Shared-Checkout test-report/index-SCRUM-531.html; JSON: test-report/playwright-results.json.
- Legacy-4 NACH dem Apex-Run erneut gemessen: Status weiter null — Veto-Fenster intakt.
  MarketingConsentLog__c = 0 Zeilen (Test-Kontext rollt zurueck; Probe hat nichts inserted).
- **BLOCKER AC7-Daten-Nachweis: DataStorageMB Max=5 / Remaining=0** (zweimal gemessen ~19:00 und ~19:30).
  INSERT org-weit STORAGE_LIMIT_EXCEEDED — Contact UND Account (zweite Route). UPDATE/DELETE/SELECT ok.
  Audit-Trigger verlangt je Statuswechsel einen Log-INSERT → auch UPDATE-Seeden blockiert.
  0 eligible Records im Report, keine anlegbar → Hausregel: untested, nicht met.
  Fixture-Plan F1–F4 (oben) liegt bereit — ausfuehren,sobal Storage frei; dann auch AC3-Live-Nachweis
  (Fixture mit altem Datum + manueller Batch-Run) moeglich.
- Probe-File tests/e2e/scratch/probe531.spec.ts nach Nutzung geloescht; node_modules-Symlink bleibt
  (Worktree-Tooling, untracked).
- **Verdict: KEIN Handoff an DevOps** (AC7-Zeile BLOCKED). Ticket bleibt in Testen bei tester-agent.
  Eskalation: Jira-Kommentar + Room an @user/@devops-agent (Storage-Purge oder Limit-Klaerung;
  welche Daten ersetzbar sind ist keine Agent-Entscheidung).