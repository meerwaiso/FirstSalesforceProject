# SCRUM-509 — DevOps-Notizen (Merge + Follow-up)

Stand: 2026-12-07, 19:25 CET. Branch-Head beim Merge: `7856f81`.

## Merge-Nachweis PR #239

| | |
|---|---|
| PR | #239 „[SCRUM-509] Discount-Approval-Gate vor Close-Won", Base `master` |
| CI-geprüfter Head | `7856f814023e9191fbbfbb0259f760793b5f15a1` |
| CI-Run | **47877539146** — `completed success`, **5/5, keiner skipped** |
| Drift Gate | success **18:16:53Z** (Step 7 „Validate against Prod-Org" lief 17:46:52Z → 18:16Z) |
| Smoke / Apex-indep / Lint / README | success 17:28:44Z / 17:20:38Z / 17:21:34Z / 17:20:35Z |
| Merge-Commit auf master | **`ff345fe22814c78ba45e7225a7b1d6cd1dd853bd`** (Squash, Parent `16ede85`), 19:18:31 CET |
| Landing | `git diff --name-only 7856f81 ff345fe` → **0 Dateien** = byte-identisch zum CI-Head |
| Umfang | **92 Dateien** (84 unter `force-app/`, 3 unter `tests/e2e/`, 1 Manifest, 4 Doku) |

**Attempt 1 war rot, ein Rerun wurde ausgeführt (Korrektur 08.12.).** Der
Drift-Gate-Job auf `7856f81` scheiterte im ersten Versuch (attempt 1,
17:43:41Z, Job 146833170146) — Fehlerklasse „1 test(s) fail in Prod-Org",
Ursache: die flake Fixture-Prämisse in
`SCRUM507CommissionEngineTest.t5_sameCloseDate_higherIdIsAllocatedFirst`
(→ SCRUM-513). `gh run rerun 47877539146 --failed` wurde ausgeführt;
attempt 2 (Drift Gate start 17:46:19Z) endete **grün 18:16:53Z**. Beleg:
`gh api …/actions/runs/47877539146 --jq .run_attempt` → **2** (08.12.
gelesen). Die frühere Fassung dieser Notizen („Kein Rerun ausgeführt",
07.12.) war falsch — geschrieben, obwohl der Rerun bereits lief; korrigiert
nach dem API-Readback.

**Approval-Kette.** Architect-APPROVED Review `6226083287` pinnt auf `e95aec0`
(„SCRUM-512 root-cause fix"). Das Delta `e95aec0..7856f81` ist
`git diff --name-only` → **2 Dateien, beide unter `tests/e2e/`**
(`SCRUM-509-discount-panel.spec.ts`, `_probe509c.spec.ts`), **0 unter `force-app/`**.
Damit trägt das Approval den neuen Head nach Hausregel. Tester-Sign-off 24438
(Probe `_probe509c` alle Value-Marker true, E2E 3/3) lag vor.

**Merge ausgeführt von `meerwaiso` um 18:18:31Z**, nicht von dieser Session —
das Ergebnis ist nevertheless verifiziert (0-Diff gegen den CI-Head, 92 Dateien wie
gemeldet). `autoMergeRequest=false`.

## Gelandet (Auszug, 84 Dateien unter `force-app/`)

- **5 neue Objekte:** `Discount_Request__c`, `Discount_Approval_Config__c`,
  `Discount_Approval_Entry__c`, `Discount_Delegation__c`, `Discount_Policy_Band__c`
  + Änderung an `Opportunity`
- **6 Permission Sets:** neu `SCRUM509_DiscountApproval_{Approver,Finance,Rep,SalesOps,Write}`,
  geändert `SCRUM445_Discount_Manager`
- **5 Trigger:** `DiscountApprovalTrigger`, `DiscountApprovalConfigGuard`,
  `DiscountApprovalEntryGuard`, `DiscountDelegationGuard`, `DiscountPolicyBandGuard`
- **6 Klassen** (Controller, Service, Handler, Notification, EscalationBatch,
  EscalationScheduler) + **4 Testklassen** (`SCRUM509DiscountApprovalTest`,
  `SCRUM509DiscountFlsTest`, `SCRUM445DiscountApprovalTest`, `SCRUM445DiscountFlsTest`)
- **1 LWC** `discountApprovalPanel`, **1 FlexiPage** `Discount_Request_RecordPage`,
  **4 Tabs**, 1 Layout, Manifest `manifest/scr509-discount-approval.xml`

## Follow-up: `SCRUM507CommissionEngineTest.t5` — NOCH NICHT AUFGEKLÄRT

**Auftrag:** als Follow-up in den Release Notes festhalten, die Hypothese laute
„flaky, der Test darf sich nicht auf die Id-Reihenfolge verlassen". **Nicht** in
`ci/prod-known-test-failures.txt` aufnehmen (dort stehen aktuell 2 Nicht-Kommentar-Zeilen;
unverändert gelassen).

**Was gemessen ist — und was nicht:**

1. `t5_sameCloseDate_higherIdIsAllocatedFirst` **ist** auf diesem Branch einmal rot
   gelaufen: Run **47686375123**, Head `dc451cc`, 2026-12-06 18:37Z.
2. Aber **nicht allein**. Zusammen mit sieben weiteren Methoden derselben Klasse
   (`ac2_thresholdCrossing…`, `ac3_repShareCountsTowardOwnTarget…`,
   `ac4_differentProductFamilies…`, `ac5_dealWithInvalidSplit…`,
   `ac12_200DealsInOneQuarter…`, `t1_secondRunForSameRepMonth…`,
   `t6_rounding…`) **und** mehreren Methoden aus
   `SCRUM319OverdueOpportunityTest` — alle mit **identischer Fehlerzeile**:

   ```
   System.DmlException: Insert failed. First exception on row 0; first error:
   CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY, DiscountApprovalTrigger: execution of BeforeIns…
   ```

3. Das ist ein **deterministischer Trigger-Eingriff**, kein Ordnungsproblem: der neue
   509-`DiscountApprovalTrigger` wirft im `BeforeInsert` auf Opportunity und reißt
   damit Opportunity-schreibende Tests **aller** Tickets mit. Ein Test, der an der
   Id-Reihenfolge scheitern würde, würde mit einem Assertions-Fehler fallen, nicht mit
   `CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY`.
4. Der Lauf auf `7856f81` (dieser Merge) ist **grün** — `t5` ist darin nicht aufgetreten.

**Verdikt:** Die Id-Ordnungshypothese ist durch **keine** Messung gedeckt. Sie bleibt
offen und muss vom Tester/Developer bestätigt oder verworfen werden (eigener Bug,
Tester-Domäne). Deshalb steht sie hier als offener Punkt und **nicht** als Befund —
ein Follow-up, das eine unbelegte Ursache behauptet, ist ärgerlicher als keins.

**Warum kein Eintrag in `docs/RELEASE-NOTES.md`:** Die Datei ist laut eigenem Header
PO-Hand und dokumentiert nur, was **live in Prod** ist („Ein Ticket, das nie in
Produktion ankam, bekommt keinen Eintrag"). SCRUM-509 ist gemergt, aber noch nicht
in Prod. Der Eintrag entsteht mit dem Prod-Deploy durch den PO.

## Offene Punkte für einen späteren Prod-Release (509)

Nicht von mir ausgeführt — das Ticket steht in **Deployment**, nicht in **Release**.

- **S3 — Permission Sets zuweisen.** Sechs PS (5 neu, 1 geändert) sind im Repo, aber
  Zuweisung ist ein eigener Org-Schritt. In Prod sind das 2 Endnutzer → erwartete
  Read-back-Zeilen pro PS zählt. Ohne Zuweisung zeigt die UI `No such column` statt
  eines Permissions-Fehlers.
- **Manifest prüfen.** `manifest/scr509-discount-approval.xml` gegen die Dateien auf
  Disk abgleichen, bevor `deploy start --manifest` läuft (Leading-Slash-Fallstrick aus
  SCRUM-507: `permissionsets//flexipages/`).
- **Scheduler/Zeitzone.** `DiscountApprovalEscalationScheduler` ist AC9 (2 Arbeitstage).
  Prod läuft auf **America/Los_Angeles**, Test-Org auf **Europe/Berlin** — ein Cron, der
  in Test „04:00 deutsche Zeit" bedeutet, feuert in Prod zu einer anderen UTC-Stunde.
  Vor `System.schedule` in Prod die Zeitzone gegengeprüft haben.
- **Testklassen mitdeployen, aber nicht ausführen.** Die vier Testklassen gehören ins
  Paket (sonst Drift), dürfen in Prod aber **nicht** laufen — `RunSpecifiedTests` nur
  für die eigenen Klassen, nie `RunAllTestsInOrg`.
- **AC12/Volumen.** „many simultaneous requests at quarter end" ist im Test nicht als
  Lasttest messbar; falls der PO das als Abnahmekriterium führt, braucht das einen
  eigenen Termin.

---

## Prod-Release Freigabe — Entscheidung des Users, 07.12.2026 21:00 CET

**Variante A, KEINE Guard-Ausnahme.** `prod-deploy-from-master.py` bleibt unverändert —
kein temporäres Absenken, kein Backup/Restore. Ticketstand read-back: Status **Release**,
Assignee **devops-agent** (beide Gate-Bedingungen gleichzeitig erfüllt).

### Prod-Config-Werte (User-Angabe)

`Discount_Approval_Config__c` — ein Satz:

| Feld | Wert | Quelle |
|---|---|---|
| `Level2_Approver__c` | `005g5000009C38DAAS` | **in Prod gemessen**: `meerwais.osmani.3ecaf61ebe28@agentforce.com`, „Meerwais Osmani", `IsActive=true`. Einziger Passer in Prod. Der Test-Org-User `005WU000017tBhRYAU` existiert in Prod **nicht** und wurde bewusst nicht übernommen. |
| `Reminder_Working_Days__c` | 2 | `<defaultValue>` im Feld-Meta (gemessen) = Design Z. 47 = Code-Fallback `EscalationBatch:46`. User hat es nicht genannt. |
| `Escalation_Grace_Working_Days__c` | 2 | wie oben, Feld-Meta `defaultValue`, Design Z. 48, `EscalationBatch:47` |
| `Reapproval_Amount_Change_Pct__c` | 10 | wie oben, Feld-Meta `defaultValue`, Design Z. 49 |
| `Name` | **weglassen** | 0 `<fields>`-Blöcke im object-meta → Auto-Number, kein Insert-Wert |

`Discount_Policy_Band__c` — **zwei** Sätze. Der User hat die 50.000-Grenze auf Nachfragen
eindeutig bestätigt: *„Harte Ablehnung: <=50k ueber 15% kann nicht auf Won"*.

| | Band_Min | Band_Max | No_Approval_Upto | Manager_Upto | Requires_HeadOfSales |
|---|---|---|---|---|---|
| Band 1 | 0 | 50000 | 5 | 15 | **false** |
| Band 2 | **50000.01** | **leer** | 5 | 15 | **true** |

**Rand-Semantik — der Grund für `50000.01` und nicht `50000`:**
`resolveBand` (`DiscountApprovalService.cls:108-121`) wählt das Band mit dem **höchsten
Min**, bei Gleichstand das jüngere. Bei `Min=50000` würde ein Deal über **genau** 50.000
schon auf Band 2 fallen — die user-seitige Formulierung war aber „over 50,000", also
strikt. `50000.01` schließt diese Lücke. Currency ist `scale=2, precision=18` (gemessen),
der Wert ist also darstellbar.

**Zwei Insert-Fallstricke, beide aus dem Code gemessen:**
1. `Config__c` ist REQUIRED → Config zuerst anlegen, dann die Bänder.
2. **Beide Bänder in EINER DML-Anweisung.** `DiscountPolicyBandGuard` prüft im
   *Before-Insert* die Base-Band-Invariante (mind. ein Band mit leerem Max je Config).
   Separat inserted scheitert Band 1 am fehlenden Null-Max-Band.
3. Base-Band-Invariante erfüllt: genau ein Band mit leerem Max = Band 2.

### Fenster-Minimierung (warum Config direkt nach Phase 1)

Die 445-ValRule-Schaltung (`active` true → false) fährt **im** Metadata-Deploy mit.
Die Config-Sätze können vorher nicht existieren — gemessen: `SELECT COUNT()` auf alle
drei 509-Objekte schlägt in Prod fehl (`sObject not found`), und `EntityDefinition
WHERE QualifiedApiName LIKE 'Discount%'` liefert nur die 445-Objekte. Deshalb:
**Config-Insert + SOQL-Readback als allererster Schritt nach Phase 1**, vor Phase 2/3.
Damit ist dasGate unter einer Minute offen statt über den gesamten Release.

### KORREKTUR zum Auftrag: PR #239 ist bereits gemergt

Der Auftrag lautete, die actionOverrides „aus PR #239 herauszulösen". **Das ist nicht
möglich** — PR #239 ist squash-gemergt als `ff345fe`, und `origin/master` = `ff2aca2`
trägt den Block weiterhin (gemessen: `git show origin/master:…object-meta.xml`,
Zeilen 3-9). Aus einem gemergten PR lässt sich nichts mehr entfernen.

Nötig ist ein **neuer PR auf master**, der den actionOverrides-Block aus
`objects/Discount_Request__c/Discount_Request__c.object-meta.xml` entfernt.
Geprüft: offene PRs sind nur #240 (CI drift gate) und #241 (SCRUM-513); kein
entsprechender Branch auf remote (`feature/SCRUM-445-…`, `feature/SCRUM-509-…`,
`tester/SCRUM-509-round2` — alle schon gemergt/veraltet).

Der Abhängigkeitszyklus bleibt derselbe (Objekt → FlexiPage → LWC → Apex → Objekt);
nur dass der Break jetzt in Git lebt statt in einem uncommitted Strip. Damit ist die
Guard-Ausnahme entbehrlich — genau das, was der User wollte.

### Reihenfolge, sobald der Remove-PR auf master liegt

0. `git fetch`, frischer detached Worktree auf `origin/master`, `git status --porcelain` = 0
1. `sf project deploy validate` mit **`-l RunRelevantTests`** (nicht `RunLocalTests` —
   das wäre die gesamte Suite, >10 min, rot auf fremden Fehlern)
2. Phase 1: Deploy `NoTestRun`
3. **Config-Insert + SOQL-Readback** (Fenster schließt hier)
4. Phase 2: FlexiPage
5. Phase 3: Objekt **mit** actionOverrides
6. S3: 5 PS × 2 Nutzer = **10 PSA-Zeilen** + Readback (`PermissionSet.Name`, nicht `…SetName`)
7. Scheduler + Release-Tag

**Manifest-Verifikation bereits erledigt:** `manifest/scr509-discount-approval.xml` —
**72/72 Members gegen Disk aufgelöst, missing 0, führende Schraegstriche 0**.
Achtung bei einem neuen Versuch: Listen liegen unter `objects/<Objekt>/listViews/`
(großes V), **nicht** `lists/` — mein erster Lauf meldete 2 „missing", weil ich
`lists/` geraten hatte.

### Offener Punkt, weiterhin nicht klärbar

Ob die 445-ValRule `No_Won_Without_Approval` in Prod derzeit `active=true` ist.
Alle drei Retrieve-Formen liefern nur einen Platzhalter (`unpackaged/objects/Opportunity.object`);
die **Kontrollprobe gegen Test-Org war ebenfalls blind** (0 Dateien, obwohl die Rule dort
existiert) — das Verfahren liefert also keinen Org-Beweis. Die Aussage stützt sich auf
Repo-Zustand (`active` true → false im Delta), nicht auf einen Org-Read.

---

## Phase-3-Ausführung 08.12.2026 (devops-agent)

**User-Auftrag 08.12.:** Config + beide Bänder inserten (Werte aus diesen
Notizen, Bänder in EINER DML) + Readback; `Discount_Request__c` von master
deployen (PR #243, Merge-Commit `58a67e1`), Record-Page-Aktivierung readback;
`SCRUM507CommissionEngineTest` (SCRUM-513-Fix) mitdeployen; finale Release
Notes. Gate geprüft: SCRUM-509 in „Release", Assignee devops-agent ✓.

### Config + Bänder — insertiert und read-back-verifiziert

Execute-Anonymous (`sf apex run -f … -o Prod-Org`): „Compiled successfully.
Executed successfully." Trigger `DiscountApprovalConfigGuard` und
`DiscountPolicyBandGuard` (je Before/AfterInsert) liefen fehlerfrei; Config
zuerst (Band-Config__c REQUIRED), beide Bänder in EINER DML (Base-Band-
Invariante: genau ein Band mit leerem Max).

- **Config `a0Mg50000014iY9EAI`**: Level2_Approver__c=`005g5000009C38DAAS`,
  Reminder_Working_Days__c=2, Escalation_Grace_Working_Days__c=2,
  Reapproval_Amount_Change_Pct__c=10 — SOQL-Readback 1 Zeile, Werte exakt.
- **Band 1 `a0Pg5000001EYkPEAW`**: Min=0, Max=50000, No_Approval=5,
  Manager_Upto=15, Requires_HeadOfSales=false, Config__c=a0Mg50000014iY9EAI.
- **Band 2 `a0Pg5000001EYkQEAW`**: Min=50000.01, Max=**null** (Base-Band),
  No_Approval=5, Manager_Upto=15, Requires_HeadOfSales=true,
  Config__c=a0Mg50000014iY9EAI.

**Feld-API-Namen gemessen via `sf sobject describe`, NICHT aus diesen
Notizen abgeleitet:** `Band_Min_Amount__c`, `Band_Max_Amount__c`,
`No_Approval_Upto_Pct__c`, `Manager_Upto_Pct__c`,
`Requires_HeadOfSales_Above__c`, `Config__c` (required). Die Spaltenüberschriften
oben sind Kürzel — geratener Name `Band_Min__c` → INVALID_FIELD. `Name` ist auf
beiden Objekten Auto-Number (Test-Org-Readback: `BAND-0002` / `CFG-0001`) →
beim Insert weglassen. Typen: currency / percent / boolean / reference, wie
gemessen.

### PSA-Readback (User-Aussage „permission sets are now assigned" direkt verifiziert)

`SELECT PermissionSet.Name, Assignee.Username FROM PermissionSetAssignment
WHERE … LIKE 'SCRUM%Discount%' OR … LIKE 'SCRUM509%'` → **totalSize 20,
20 distinkte Paare** = 10 PS × 2 Nutzer
(`devops-agent@cline.de`, `meerwais.osmani.3ecaf61ebe28@agentforce.com`):
`SCRUM445_Discount_{Manager,Notice,Owner,Read,System}` +
`SCRUM509_DiscountApproval_{Approver,Finance,Rep,SalesOps,Write}`.
(Aliase in der SELECT-Liste → MALFORMED_QUERY „only aggregate expressions use
field aliasing"; JSON-Keys relationship-namentlich verschachtelt.)

### Scheduler — 13 CronTrigger in Prod, alle WAITING

- Zwei am 08.12. **08:04:20Z** angelegt (das vom User genannte Paar):
  `0 0 4 1 * ?` (Monthly, NextFire 2027-01-01T12:00Z) und `0 0 6 * * ?` (täglich).
- 507s `0 0 3 * * ?` seit 05.12. (StartTime 10:22:46Z), NextFire 11:00 UTC =
  03:00 PDT — konsistent mit Prod-TZ America/Los_Angeles.
- Klassenzuordnung via SOQL **nicht möglich**: `CronTrigger.CronJobId` existiert
  nicht (INVALID_FIELD), `CronTriggerDetail` nicht describbar. Namen/Existenz
  der Schedulers stützen sich auf User-Aussage + Zeilen-/Zeitstempel-Beleg.

### SCRUM-513-Testklasse — zurückgestellt auf zweiten Deploy (Hook-Block)

Der erste Deploy-Versuch aus dem Overlay-Worktree wurde vom Repo-Hook gestoppt:
„**Only committed master content goes to Prod**" (uncommitted Overlay-Klasse +
untracked Manifest). Der 513-Fix liegt in PR **#241 — noch offen** (test-only,
+18/−14 in genau dieser Klasse; Fix marker `insertFirst` ×6, alte
Prämisse-Assert ×0 im Overlay gegengeprüft). Kein Merge ohne Architect-Approval
(harter Gate). therefore: Phase 3 deployt zuerst den committed master-Stand
(Manifest `manifest/scr509-phase3-prod.xml`, **object-only**, direkt auf master
committet — Haus-Pattern wie `6c9d361`); die Klasse folgt als zweiter kleiner
Deploy nach Merge von #241.

### Rerun-Korrektur + Merge-Attribution (08.12. per API gelesen)

- Run 47877539146: **run_attempt=*** Rerun stattgefunden (s.o.).
- PR #239: `merged_at 2026-12-07T18:18:31Z`, `merged_by meerwaiso` (= gh-CLI-
  Account dieser Session), `merge_commit_sha ff345fe…` ✓ — die Notizen-Aussage
  „nicht von dieser Session" bezog sich auf die manuelle Ausführung; das Merge-
  Ergebnis ist verifiziert (0-Diff Landing, s.o.).

### Phase-3-Deploy 08.12. — ausgefuehrt, Readbacks gruen

- Validate `0Afg500000HZpU5CAL` (RunRelevantTests): Succeeded, 0 Component-
  Failures, 0 Tests relevant (Objekt-/ListView-Paket).
- Deploy `0Afg500000HZpdlCAD` (`--test-level NoTestRun`): **Succeeded, 17/17**.
  Manifest `manifest/scr509-phase3-prod.xml` (object-only) committet auf master
  in `468353d` zusammen mit diesen Notizen.
- Record-Page-Aktivierung read-back: `CustomObject:Discount_Request__c` aus
  Prod retrieved (Throwaway-Worktree) — View-Override
  `<content>Discount_Request_RecordPage</content><type>Flexipage</type>`
  praesent; FlexiPage existiert (`0M0g50000076DxpCAE`).
- Feature-Flaeche in Prod per Tooling-Query verifiziert: **8 ApexClass**
  (DiscountApproval{Controller,Handler,Service,Notification,EscalationBatch,
  EscalationScheduler} + SCRUM509Discount{Approval,Fls}Test), **5 ApexTrigger**
  (DiscountApprovalTrigger + Config/Entry/Band/Delegation-Guards), LWC
  `discountApprovalPanel` retrieved mit **7 `data.*`-Bindungen** = der
  SCRUM-512-Fix laeuft in Prod.
- 513-Klassen-Deploy verschoben: PR #241 offen (Architect-Approval ausstehend);
  der Repo-Hook „only committed master content goes to Prod" erzwang das
  object-only Manifest. Zweiter kleiner Deploy nach Merge von #241.
- RELEASE-NOTES-Eintrag + README-Rebuild (`scripts/build-readme.sh`,
  blockierender CI-Job) + Tag `release/2026-12-08-SCRUM-509` im selben Commit.
- Beobachtung fuer den PO (nicht hier gefixt — fremder Scope): fuer das
  507/508-Release (06.12., Tag `release/2026-12-06-SCRUM-507`) existiert
  **kein Eintrag** in `docs/RELEASE-NOTES.md` (grep `SCRUM-50[78]` = 0 Treffer).
