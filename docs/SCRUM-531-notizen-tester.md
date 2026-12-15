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

## Update 2026-12-15 ~22:00 — Storage gelöst; AC7-Daten-DEFECT → SCRUM-532; AC3-Live grün
- Storage: User hat alte TEST-Fixtures entfernt; DataStorageMB Remaining=2 (DevOps ebenfalls gemessen).
  Seeding funktioniert; Probe-Sweeps hinterließen 0 Reste (Contact + MarketingConsentLog__c gemessen).
- **AC3-Live-Beweis GREEN** (Spec-Test 'AC3 Live'): Fixture F5 (erteilt, Datum = heute-25Mon) wurde per
  synchronem `new MarketingConsentExpiryBatch().execute(null)` auf `Einwilligung_abgelaufen` gekippt;
  genau EINE Automatisch-Audit-Zeile (erteilt→abgelaufen) danach vorhanden. Produktions-Batch, Live-Org.
- **AC7-Daten: DEFECT — Bug SCRUM-532** (Blocks-Link auf SCRUM-531, Assignee Developer-Agent):
  ReportType `ContactList` = Standardtyp 'Accounts & Contacts' (Analytics-API-Describe), hasOuterJoin=False,
  scope=organization = 'All accounts' → Kontakte OHNE AccountId werden strukturell ausgeschlossen.
  Beweis: 3 Fixtures NA (ohne Account) / AC (mit Account 001WU0000242xNGYAY) / MW (ohne Account, Owner Meerwais),
  alle gate-true+erteilt (SOQL=3) → Report Total=1, nur AC. NA vs. AC differieren nur in der AccountId.
  Cache/Timing ausgeschlossen (Total 0 über 90+s stabil + echter Widget-Refresh-Klick; zweiter Lauf mit
  AC-Fixture → Total 1 in <10s). Impact Test-Org: 517/696 Kontakte (74%) ohne AccountId → fehlen still
  in der Verlängerungsliste. Legacy-4 haben durchgängig AccountId. Die Org hat nur 12 Standard-Reporttypen,
  einziger kontaktbezogen = 'Accounts & Contacts' → kein Standard-Ersatz; Fix braucht Architect-Entscheid
  (Custom ReportType mit Contact-Primary / anderes Artefakt / PO-AC-Änderung).
- AC7-Struktur-Test bleibt grün (Total==SOQL; fixture-frei 0==0).
- Spec-Änderung: AC7-Daten-Test seedet F2 jetzt MIT AccountId (Gruppierung CLI(1)+Meerwais(1) bleibt nach
  Fix gültig); F1 bleibt ohne Account = TDD-rotes Signal bis SCRUM-532 gefixt ist.
- Probe-Files scratch/probe2531.spec.ts + probe3531.spec.ts gelöscht (Wegwerf-Diagnostik).
- REST-Lesewege (verifiziert): `sf api request rest [URL] -o Test-Org -X POST -b <file>`; POST-Body über die
  CLI braucht den Envelope {"mode":"raw","data":{}}; Report-Describe = /services/data/v62.0/analytics/reports/<id>/describe;
  reportTypes-Liste liefert eine nackte Liste; reportTypeMetadata enthält primaryEntityField/scopeInfo/hasOuterJoin.
- **Verdict: SCRUM-531 zurück zu Developer-Agent, Spalte 'In Bearbeitung'** (Defekt-Pfad, Bug SCRUM-532).
  Nach Fix + Re-Test (AC7-Daten-Test grün, Suite komplett) erst wieder Handoff an DevOps.

## Retest 2026-12-15 ~22:30 — SCRUM-532-Fix verifiziert: 4/4 GREEN → Handoff an DevOps
- Head af27c57 (Branch synchron; Diff bb7da12..af27c57 = CRT `Marketing_Kontakte.reportType-meta.xml`
  + Report-XML + 2 Manifeste + Notizen/Design — kein Produktionscode).
- Report-ID UNVERAENDERT (00OWU00000SFnRh2AL); Analytics-Describe: reportType
  `Marketing_Kontakte__c` (Label 'Marketing-Kontakte'), scope organization,
  Gruppierung `Contact.Owner.Name__lookup`, Filter unveraendert (Gate True + 'Einwilligung erteilt').
- Voller Lauf tests/e2e/SCRUM-531.spec.ts: **4 passed / 0 failed / 0 skipped (1.5 min)**.
  AC7-Daten-Test (war rot by design) GRUEN: F1 (OHNE AccountId) erscheint im Report =
  zeilenweiter Nachweis fuer den PO-Massstab (24643); F2 (Owner Meerwais, mit Account) erscheint;
  Owner-Gruppen CLI(1) + Meerwais(1) gerendert; F3 (Gate false) / F4 (widerrufen) fehlen;
  Total == SOQL-Zaehler (2). AC3-Live (Produktions-Batch -> abgelaufen + genau 1 Automatisch-Zeile)
  wieder gruen. AC1/AC9/AC8+ UI gruen.
- Org danach (gemessen): Fixtures 0, MarketingConsentLog__c 0 Zeilen, Gate-True gesamt 0,
  Legacy-4 Status weiter None — Veto-Fenster intakt, migrateLegacy nie ausgefuehrt.
- HTML-Report: Shared-Checkout test-report/index-SCRUM-531.html (Lauf 2026-12-15 ~22:30).
- **Verdict: SCRUM-531 + SCRUM-532 -> DevOps-Agent, Spalte 'Deployment'** (PR #262).
  Achtung fuer DevOps: dieser Notizen-Commit moved den PR-Head von af27c57 — CI-Verdict
  muss auf dem neuen Head liegen, bevor gemergt wird (docs-only-Diff).