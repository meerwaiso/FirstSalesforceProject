# Prod-Release-Buendel 27.12.2026 — Notizen (DevOps-Agent)

User-Auftrag (27.12., Telegram-DM): „deploy the finished tickets now: SCRUM-530, 564, 565, 566,
567, 568 and 569, from master, with 564 before 565 before 566, or all together.
Do not wait for SCRUM-570." — 570 ist nicht auf master (nur Branch wt-570) und wurde
vereinbarungsgemaess ausserhalb dieses Releases fixt.

## Tickets
- **SCRUM-530** (Account-Lock-Fix): VERIFIZIERT BEREITS IN PROD — Body von
  `AccountLockClearHandler` in Prod == master-Datei (normalisiert IDENTICAL,
  LastModifiedDate 2026-12-15T15:52Z, Commit 9778801 vom 15.12.). Nicht im Bundle;
  Assignee po-agent (Haus-Regel: schon-in-Prod-Altticket). Kommentar mit Beleg folgt.
- **SCRUM-564** Product Recall (#306 7e8ad3d + #307 485e26b Feiertags-Delta)
- **SCRUM-565** Einsatzplanung (#309 1b33f7d + #310 a27ce8b Activation/Tab)
- **SCRUM-566** Ersatzteilverwaltung (#311 0d155f4) — enthaelt auch **567** (8 Record-
  Layouts) und **568** (Related-Lists-Delta auf Delivered_Device-/Einsatz-Layouts):
  alle drei Tickets liefen ueber denselben Squash, auf master bestaetigt (git ls-tree).
- **SCRUM-569** Duplikatregeln-Testfixes (#312 2acd8c2)
- Reihenfolge „564 vor 565 vor 566": ein Paket — Salesforce ordnet Abhaengigkeiten
  innerhalb eines Deploys selbst (release-deploy.py-Doku). 565 referenziert
  Delivered_Device__c (564) — Validierung beweist die Aufloesung. B1 aus dem
  565-Design (Delivered_Device__c fehlt in Prod) wird mit diesem Bundle geklaert.

## Worktree
/home/fino/Desktop/SoftwareProjects/Salesforce/wt-release-20261227 @ detached
origin/master **2acd8c2** = Deploy-Basis (check_master: HEAD==origin/master, Tree clean).

## Bundle-Manifest (aus dem Diff erzeugt)
- Quelle: `git diff 3d4b987 (Tag release/2026-12-25-buendel) .. origin/master`,
  nur force-app/ → 393 Dateien → **318 Member**.
- **FALLE (2 Regenerations gekostet):** Suffix-Slicing mit Magie-Zahlen
  (`[:-16]` fuer `.field-meta.xml` = 15 Zeichen) kuerzte Member lautlos ab
  (`Serial_Number__` statt `...__c`). Der Cross-Check gegen die 7 Phase-Manifeste
  fing es. Regel: `stem = name[:-len(SUF)]`.
- Cross-Check: alle Member aus scr564-phase1/23/4 + scr565-phase1/2/3/4 im Bundle;
  jeder Member hat eine Datei auf master; keine ungemappten Echt-Komponenten.
- Typen: ApexClass 50, ApexTrigger 18, CustomField 152, CustomObject 22 (inkl. Case),
  CustomTab 4, FlexiPage 4, LightningComponentBundle 4, ListView 1, PermissionSet 19,
  Report 9, ReportType 5, ValidationRule 6.
- **Case.object-meta.xml** (Test-Org-Retrieve 25.12., 226 Zeilen) als CustomObject-
  Member `Case` ENTHALTEN — noetig fuer die Case-Seiten-Aktivierung von 564
  (View/Large → Case_Recall_RecordPage). Entscheidung gem. 564-Notizen („Prod-
  Placement muss beim Release eine bewusste Entscheidung sein"): die Seite ist
  User-Followup-gemaess als RICH page komponiert (PR #307: header+main+tabset+
  sidebar, Quelle Org-Retrieve Opportunity_Record_Page) → Deploy: JA.
  Prezedenz: dieselbe Datei am 25.12. erfolgreich in Test-Org (Validate
  0AfWU00000eDL610AG). Drift-Risiko begrenzt auf die im Dokument stehenden Settings
  (compactLayoutAssignment SYSTEM, enableFeeds true, sharingModel ReadWriteTransfer …).
- 16 Testklassen im Paket; KEINE aus ci/prod-known-test-failures.txt.

## Drift-Gate (zwei Naechte rot — erklaert, kein Release-Blocker mehr)
- Nachtlaeufe 26.12. + 27.12. (08:0x): FAILED — `SCRUM564ImmutabilityTest.
  contactImmutable_correctionWorks`, `DUPLICATES_DETECTED` (Prod-Duplikatregeln vs.
  Test-Fixtures). Kein Komponenten-Drift gemeldet.
- Ursache: 564-Test lief gegen Prod-Duplikatregeln; **SCRUM-569** (gemergt 27.12.
  13:11, NACH dem Nachtlauf) ist genau dieser Fix (Fixture-Separation) und ist im
  Bundle. Der naechste Nachtlauf muss gruen sein — sonst nachziehen.

## Org-Steps nach dem Deploy (aus den Designs, mit Read-back)
1. `System.schedule('SCRUM-564 RecallDeadline', '0 0 7 * * ?', new RecallDeadlineScheduler())`
   — 564 Scheduler-Kopf: „Prod-Org: @devops-agent beim Release. OHNE diesen Org-Schritt
   laeuft der Code nie."
2. `System.schedule('SCRUM565_EinsatzSlaBatch', '0 30 1 * * ?', new EinsatzSlaScheduler())`
   — 565 Org-Step 5: „Prod: DevOps beim Release".
3. PS-Zuweisung: 18 PS (564×6, 565×6, 566×6) an devops-agent@cline.de
   (005g5000009C4M4AAK) + Meerwais Osmani (005g5000009C38DAAS).
   Agent_Field_Access: bereits beiden zugewiesen (gemessen 27.12.).
   Read-back: `PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM56%'`.
   Vorab gemessen: keine der 18 PS existiert in Prod (0/18) — wird per Deploy angelegt.
4. Report-Ordner **Service** (Id 00lg5000007BU6nAAG): Repo-Stand accessType **Public**
   (Service.reportFolder-meta.xml, unveraendert seit 390-Aera). Die 9 neuen Reports
   (565×3 `Einsatz_*`, 566×6 `SCRUM566_*`) liegen in diesem Ordner → Ordner-Sharing
  traegt sie. Report-Level-Sharing (566 offener Punkt): bei Public-Ordner redundante
   Einzel-Shares (koennen nur Access zusaetzlich geben). Prod-Zustand per Retrieve pruefen.
5. Tabs/Pages „aktiv": Retrieve aus Prod (CustomTab×4: Ersatzteil__c, Inventur__c,
   Lagerbestand__c, Meine_Einsaetze; FlexiPage×4: Recall_RecordPage,
   Case_Recall_RecordPage, Einsatz_Planung_RecordPage, Meine_Einsaetze_AppPage)
   + Aktivierung ueber actionOverride in den Objekt-Metas (Recall__c, Einsatz__c,
   Case — Haus-Pattern 508/509/564) mitdeployt.

## Ergebnis LAUF 1 (27.12. ~14:56-14:58) — FAILED, nichts deployt
- Validierung 0Afg500000I6jg5CAB: Failed nach 2 min, 1 Komponenten-Fehler, 0/0 Tests:
  `FlexiPage Case_Recall_RecordPage: Invalid property [label] in component [flexipage:tabset]`.
- Diagnose: 564 PR #307 (aa021fc/485e26b) setzte an BEIDEN tabset-Instanzen
  (maintabs/sidebartabs) die Property `label`="Tabs". Test-Org akzeptierte sie am
  25.12. (Notizen: „Validate + Deploy Succeeded"), Prod lehnt ab. Shape OHNE label
  im selben Paket bewiesen (Einsatz_Planung_RecordPage, Recall_RecordPage,
  Meine_Einsaetze_AppPage bestehen die Prod-Validierung).
- **User-Entscheidung (Telegram-DM 27.12., clarify):** „Selbst fixen (von dir
  genehmigte Ausnahme)" — Lane-Ausnahme vom force-app-Verbot, dokumentiert hier.
- Fix: Commit **8076bc6** auf master („[DevOps-Agent][SCRUM-564] Case_Recall_
  RecordPage: 'label'-Property an flexipage:tabset entfernt") — 8 Zeilen geloescht
  (2 Blaenze), sonst byte-identisch. Deploy-Basis des Bundles ist damit 8076bc6.

## Ergebnis LAUF 2 (27.12. 15:01-15:08, proc_7d9de6971c2d, exit 0) — ERFOLG
- Validierung 0Afg500000I6oe5CAB: **Succeeded, Tests 110/110, 0 Fehler** (5 min) —
  inklusive SCRUM564ImmutabilityTest (Der 569-Fix wirkt: DUPLICATES_DETECTED weg).
- Quick Deploy 0Afg500000I6oe5CAB: **Succeeded**; Read-back: **373/373 Komponenten**,
  ApexClass 50/50 + ApexTrigger 18/18 Bodies identisch zum Repo. FERTIG nach 6.6 min.
- Deploy-Basis: **8076bc6** (Fix-Commit) = origin/master zu Laufzeit.

## Org-Steps AUSGEFUEHRT (27.12., alle mit Read-back)
1. Scheduling (anon Apex, „Compiled/Executed successfully"):
   - `08eg500000SaOxFAAV` — `0 0 7 * * ?` — WAITING (RecallDeadline, 564)
   - `08eg500000SaOxGAAV` — `0 30 1 * * ?` — WAITING (EinsatzSla, 565)
   - CronTrigger-Zahl Prod: Baseline 25 -> jetzt 27 (Baseline-Datei: prod-cron-baseline.json).
2. PS-Zuweisung: `sf org assign permset -n <18 PS> -b devops-agent@cline.de
   -b meerwais.osmani.3ecaf61ebe28@agentforce.com -o Prod-Org`.
   Read-back PermissionSetAssignment LIKE 'SCRUM56%': 25 PS (18 neu + 560/561/562),
   **alle 25 an beide User**, keine Einzelzuweisung. Agent_Field_Access war bereits
   beiden zugewiesen (vorab gemessen).
3. Verifikationen per Prod-Retrieve (Scratch-Projekt prod-verify-20261227):
   - FlexiPage x4 + CustomTab x4 vorhanden.
   - Aktivierung (actionOverride) in Prod-Objekt-Metas bestaetigt:
     Recall__c View/Large -> Recall_RecordPage (Flexipage);
     Einsatz__c View/Large -> Einsatz_Planung_RecordPage (Flexipage);
     Case View/Large -> Case_Recall_RecordPage (Flexipage).
   - Reports x9 in Prod (Service/Einsatz_Absagegruende, Einsatz_Monat,
     Einsatz_Neuplanung + 6x SCRUM566_*).
   - **Ordner Service (Prod): folderShares View fuer Meerwais Osmani** — kein
     accessType Public wie in der Repo-Datei (die steht seit 390 (b6f38ff) so im
     Repo und wurde offenbar nie als Metadaten nach Prod gebracht; Prod-Sharing
     lief per Hand/REST, Haus-Prezedenz 561: „View fuer Meerwais").
     Entscheidung: Zustand UNVERAENDERT uebernommen (Prezedenz), Divergenz Repo
     vs. Prod im Bericht genannt. Keine neuen Ordner, keine Dashboards im Bundle.

## Tag + Commits
- Tag `release/2026-12-27-buendel` auf **8076bc6** (Deploy-Basis; Prezedenz 25.12.:
  Tag auf den gemergtenmaster-Commit, RELEASE-NOTES-Commit danach ungetaggt).
- RELEASE-NOTES-Eintrag + README via build-readme.sh IMSELBEN Commit (CI-Gate).
- Buendel-Notizen-Datei: docs/SCRUM-564-569-buendel-release-notizen.md (diese Datei).

## Checkliste (aus 25.12.-Prezedenz)
1. Verdict + Deploy-Id + Tests + Read-back aus Logs
2. PS-Zuweisung Prod (18 PS an beide User), Read-back
3. Tag release/2026-12-27-buendel auf 2acd8c2 (Deploy-Basis; nie archiv/, kein push --tags)
4. docs/RELEASE-NOTES.md Eintrag + README via scripts/build-readme.sh IMSELBEN Commit (CI-Gate!)
5. Pro Ticket: Kommentar (Deploy-Zusammenfassung, Release-Tag, Read-back) + Assignee po-agent + Status Erledigt (Transfer 41) — wenn aus Release verfuegbar
6. Raum-Meldung an User mit den 4 Pruefpunkten + Belegen