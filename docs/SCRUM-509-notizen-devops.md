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

**Kein Rerun ausgeführt.** Die Anweisung lautete, den fehlgeschlagenen Drift-Gate-Job
einmal neu zu starten. Zum Prüfzeitpunkt (18:08–18:13Z) war das Gate auf `7856f81`
**nicht rot, sondern `in_progress`** — Step 7 lief bereits ~27 min (Referenz: der grüne
Lauf auf `e95aec0` brauchte insgesamt 21 min). Es gab keinen Failed-Job, den
`gh run rerun --failed` hätte treffen können. Der Lauf wurde abgewartet und lief
**grün** durch. Die Prämise „rot auf 7856f81" hat sich nicht bestätigt.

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
