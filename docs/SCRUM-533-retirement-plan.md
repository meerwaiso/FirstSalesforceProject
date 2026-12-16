# SCRUM-533 — Retirement-Plan: SCRUM-359 Legacy-Consent-Artefakte

**Autor:** Architect-Agent · **Stand:** 16.12.2026 · **Ticket:** SCRUM-533 (Story)
**Status:** Zur PO-Freigabe — **keine Löschung vor Freigabe** (PO 24656: „no deletion before I approve the plan")

## 1. Ziel

Die SCRUM-359-Legacy-Artefakte aus beiden Orgs entfernen, ohne das SCRUM-531-System zu beschädigen:

- Feld `Contact.NewsletterConsent__c` (Checkbox)
- Feld `Contact.ConsentDate__c` (Datum)
- Validation Rules `NewsletterConsent_DatumPflicht`, `NewsletterConsent_DatumKeineZukunft`
- Permission Set `SCRUM359_NewsletterConsent` (inkl. Zuweisungen: Test-Org 1, Prod 2)
- Begleitartefakte: 2 Layout-Einträge, 4 Apex-Klassen (siehe §5 Phase 1), E2E-Specs

## 2. Hard Gates — Status

| Gate | Vorgabe (Ticket) | Status |
|---|---|---|
| 1 | Consumer-Enumeration pro Org (Felder, VRs, Apex, Flows, Reports, Layouts); bei live Consumers → Stop an PO | **ERLEDIGT** (§3). Ergebnis: **keine live Consumer** → keine Scope-Entscheidung nötig |
| 2 | GDPR-Export der 4 Test-Org-Legacy-Datensätze vor jeder Löschung | **AUSGEFÜHRT 16.12.2026** (§4). Prod: 0 Datensätze (gemessen) → kein Export; Laufzeit-Re-Verify bleibt Pflicht |
| 3 | Keine Migration irgendwo | **EINGEHALTEN** — `migrateLegacy()` bleibt eingefroren (Veto) und ist obsolet: Prod 0 Datensätze; die 4 Test-Org-Datensätze werden exportiert, nicht migriert (User-Entscheidung via PO 16.12.) |

## 3. Gate 1 — Enumerationsergebnis (16.12.2026, alle Werte gemessen)

| Kategorie | Test-Org | Prod-Org | Nachweis (befoligter Weg) |
|---|---|---|---|
| Legacy-Felder (Artefakte) | existieren; `NewsletterConsent__c=true`: **4** (exportiert, §4) | existieren; `=true`: **0** | SOQL `COUNT()` je Org |
| Validation Rules | 2 Legacy-VRs (Repo); neue SCRUM-531-VRs referenzieren Legacy **nicht** | wie links | `git grep` mit Wortgrenzen (`\b…\b`) |
| Apex-Klassen | 307 Klassen: **6 Referenzen** (§3.2) | 304 Klassen: **dieselben 6** | Tooling-Query `ApexClass` Body-Grep, Wortgrenzen |
| Apex-Triggers | 63: **0 Referenzen** | 63: **0 Referenzen** | Tooling-Query `ApexTrigger` Body-Grep |
| Flows | **0** FlowDefinition-Records → explizit keine | **0** → explizit keine | Tooling-Query `FlowDefinition` (Records, nicht `COUNT()`) |
| Reports | **31/31 gescannt, 0 Treffer** | **25/25 gescannt, 0 Treffer** | Analytics-Liste + Voll-GET je Report, Feld-Grep |
| Dashboards | **0** | **0** | Analytics-Endpoint |
| Layouts | 2 Einträge im Contact-Layout (Repo-Artefakt, deployed) | wie links | Repo-Grep + Deploy-Record |
| PS-FLS-Grants | `SCRUM359_NewsletterConsent` (Artefakt) **+ `SCRUM314_ContractFields` (DRIFT — §3.3)** | nur `SCRUM359_NewsletterConsent` | `PermissionSet:*`-Retrieve (139 PS je Org), Feld-Grep |
| PS-Zuweisungen | SCRUM359: devops-agent (1); SCRUM314: devops-agent (1) | SCRUM359: devops-agent + Meerwais Osmani (2); SCRUM314: **0** | SOQL `PermissionSetAssignment` |
| List Views (über Gate hinaus) | 10 (9 echte + `__Recent`), **Name-Ebene clean** | 11, **Name-Ebene clean** | `/ui-api/list-ui/Contact`; Spalten-Ebene nicht per CLI ermittelbar (siehe Gap) |
| E2E-Specs (Repo) | SCRUM-359 (eigenes Artefakt), SCRUM-453 (AC-5-Survival-Assert), SCRUM-470 (nur Kommentar), SCRUM-531 (clean) | — | Repo-Grep |
| Manifests (Repo) | `scrum359-phase1/2`, `release-offene-faelle-*` = historische Release-Records → **behaltensein** | — | Repo-Grep |

**Bounded Gap (List Views):** Der List-UI-Payload enthält keine Spalten/Filter (Voll-GET liefert `records`, nicht Columns). Name-Ebene ist clean; List Views stehen nicht in POs Consumer-Liste; SCRUM-359s Lieferrecord nennt keine List Views. Restrisiko: gering. Optional bei Ausführung: manueller UI-Blick (Setup → List Views → Contact → Spalten/Filter).

### 3.1 Verdacht SCRUM-453/454 — ausgeräumt

- `SCRUM453ContactLeftHandler.cls`: einzige Referenz ist der **AC-9-Kommentar** („The newsletter consent fields NewsletterConsent__c / ConsentDate__c are never read nor written here" — ADR-7/AC-5). Code liest/schreibt **nichts**.
- `SCRUM453ContactLeftTest.cls`: **Test-Consumer** — Fixture setzt die Legacy-Felder, eine Methode weist `SCRUM359_NewsletterConsent` zu, ein Assert prüft „überlebt den Austritts-Mark". Wird im Retirement-PR aktualisiert (§5 Phase 1).
- SCRUM-**454**: keine Repo-Artefakte, keine Referenzen in deployedem Code beider Orgs → kein Consumer.

**Fazit Gate 1: keine live Consumer → kein Stop an PO wegen Scope-Entscheidung.** Die zwei echten Kopplungen (§3.2) und die SCRUM314-Drift (§3.3) bearbeitet der Plan.

### 3.2 Echte Kopplungen (der Plan muss sie bedienen)

1. **`MarketingConsentGoLive.cls` + `SCRUM531MarketingConsentGoLiveTest.cls`** — One-Shot-Go-Live-Werkzeug, **bereits in beiden Orgs ausgeführt** (Test-Org Backfill 692/4, Prod 20/20 — Belege 24654/24657). Keine externen Aufrufer (Repo-Grep: nur eigene Testklasse). Nach Feld-Löschung nicht mehr kompilierbar. → **mit retired** (Phase 1). `migrateLegacy()` ist eingefroren und obsolet (Gate 3).
2. **`SCRUM453ContactLeftTest.cls`** — Legacy-Fixture + PS-Zuweisung + Survival-Assert. → Update im Retirement-PR (test-only; Mark/Aggregation-Asserte bleiben; Tester verifiziert).
3. **`SCRUM314_ContractFields` (nur Test-Org)** — siehe §3.3.

### 3.3 Fund: SCRUM314-Drift (Test-Org)

`SCRUM314_ContractFields` granted in **Test-Org** FLS auf **beide** Legacy-Felder (`readable=true`, `editable=false`) — unter **41** Feldeinträgen. Die **Repo**-Kopie hat nur **2** Einträge (`Contact.Friendly__c`, `Contact.Additional_Comment__c`); die **Prod**-Kopie ist clean (0 Legacy-Einträge, 0 Zuweisungen). → Org-seitige Drift (PS wurde außerhalb des Repos verbreitert). **Plan:** chirurgische Entfernung der 2 Consent-Einträge aus der ORG-PS vor der Feld-Löschung (§5 Phase 2) — **nicht** die Repo-Kopie redeployen (die würde 39 Einträge löschen). Drift-Remediation = eigene PO-Entscheidung (Hygiene-Fund, §7 Punkt 3).

## 4. Gate 2 — GDPR-Export (ausgeführt, 16.12.2026)

- **Pfad:** `/home/fino/exports/SCRUM-533-legacy-consent-export-2026-12-16.csv` (617 Bytes, **4 Zeilen**)
- **SHA256:** `abacf0b9bbfdebd95a2f364f9b59db753090a8272be135c3e87b43eca8f96665`
- **Spalten:** Id, Name, Email, NewsletterConsent__c, ConsentDate__c, MarketingConsentStatus__c, CreatedDate, LastModifiedDate, Owner.Name
- **Datensätze:** `003WU00001rHAK8YAO` (A1), `003WU00001rHOjdYAG` (A2), `003WU00001rHOlFYAW` (B1), `003WU00001rHOmrYAG` (B2) — alle `ConsentDate__c=2026-06-30`, `MarketingConsentStatus__c=null` (wie ausgemustert: Veto-Fenster intakt)
- **Re-Run-Verfahren** (bei Bedarf bei Löschungszeit): SOQL `SELECT … FROM Contact WHERE NewsletterConsent__c = true` → CSV → SHA256 notieren. Fixtures sind eingefroren; Stand ändert sich nicht.
- **Prod:** 0 Legacy-Datensätze → kein Export (Zählung beim Löschungs-Run neu verifizieren — Ticket-Pflicht).
- Hinweis: CSV enthält Test-Fixture-Daten (Name/Email), liegt außerhalb des Repos (keine Personendaten in GitHub).

## 5. Retirement-Plan (Phasen, Reihenfolge, Verifikation, Rollback)

**Ausführungs-Schranke (Deny-Regel, House-Präzedenz SCRUM-517 P5 / SCRUM-434):** Agenten dürfen destructive Deploys **nicht ausführen** (Deny-Regel `*destructiveChanges*`; Tooling-API-DELETE auf FieldDefinition ist zudem blockiert: `INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY` + maskierte IDs). **Alle Löschungen in den Orgs führt der USER aus** — UI bevorzugt (Setup → Object Manager → Feld/VR/Löschen; Setup → Permission Sets; Setup → Apex Class) oder CLI mit dem vorbereiteten Manifest. Manifest-Datei darf **nicht** `destructiveChanges.xml` heißen (Genehmigungsregeln) → Name: `manifest/scr533-drop-legacy.xml`. Flag-Semantik `--post-destructive-changes` am 16.12.2026 via `sf project deploy start --help` gegen die installierte CLI verifiziert.

### Phase 0 — erledigt (Architect)
Enumeration (§3), Export (§4), dieser Plan. → **PO-Freigabe** ist das Gate für alles Folgende.

### Phase 1 — Repo (Developer, Branch `feature/SCRUM-533-legacy-retirement`)
1. `MarketingConsentGoLive.cls` + `SCRUM531MarketingConsentGoLiveTest.cls` löschen (Begründung §3.2; one-shot ausgeführt, keine Caller, nach Feld-Löschung nicht kompilierbar).
2. `SCRUM453ContactLeftTest.cls` aktualisieren: Legacy-Fixture, PS-Zuweisung und Survival-Assert entfernen (test-only).
3. Artefakte löschen: 2 Feld-Dateien, 2 VR-Dateien, `SCRUM359_NewsletterConsent.permissionset-meta.xml`, `SCRUM359NewsletterConsentTest.cls` + `SCRUM359NewsletterConsentFlsTest.cls` (+ meta), 2 Layout-Einträge im Contact-Layout, E2E `SCRUM-359_newsletter-consent.spec.ts`; E2E `SCRUM-453-kontakt-austritt.spec.ts`: AC-5-Test („consent survive the mark") entfernen.
4. Löschmanifest `manifest/scr533-drop-legacy.xml` vorbereiten (Form nach `scr517-p5-drop-fields.xml`/`scr434-drop-zombie.xml`): CustomField ×2, ValidationRule ×2, PermissionSet ×1, ApexClass ×4 (GoLive, GoLiveTest, 359Test, 359FlsTest). Plus Package-Manifest für das Layout-Redeploy (Layout-Redeploy = normaler Deploy, **nicht** destructive → agenten-ausführbar).
5. CI-Hinweis: `apex-gate.sh` auf das aktualisierte 453-Test; **Drift-Gate-Verhalten bei Lösch-PRs beim ersten Lauf prüfen** (Branch ohne Felder vs. Orgs mit Feldern) — bei Rot: Phase 2/3 unmittelbar nach Merge sequenzieren, damit Orgs nachziehen.

### Phase 2 — Test-Org (nach Merge; Executor für Daten-Schritte: PO-Entscheidung, §7 Punkt 2)
1. **SCRUM314-Drift-Chirurgie:** Org-PS `SCRUM314_ContractFields` (41 Einträge) retrievesitlich editieren — nur die 2 Consent-`fieldPermissions` entfernen — und als **normalen Deploy** zurückspielen (Repo-Kopie NICHT verwenden, §3.3).
2. **4 Legacy-Datensätze auf `MarketingConsentStatus__c = 'Keine_Einwilligung'` setzen** (PO-Fresh-Start-Regel: „exported first, then set to No consent"). Reibungsfrei: die neue VR `MarketingConsent_DatumUndQuellePflicht` feuert nur bei `Einwilligung_erteilt` (Formel verifiziert); Datum/Quelle bleiben leer; Trigger schreibt 4 Audit-Zeilen (`Manuell`) — erwarteter, ehrlicher Trail.
3. **Löschung (USER, Deny-Regel):** UI (Reihenfolge: VRs → Felder → **PS-Zuweisungen → PS** → Klassen) oder CLI: `sf project deploy start --target-org Test-Org --test-level NoTestRun --post-destructive-changes manifest/scr533-drop-legacy.xml` + Layout-Redeploy. **Vorbedingung — aus der Ausführung 16.12.:** Salesforce **verweigert die Löschung eines Permission Sets, dem noch Zuweisungen (PermissionSetAssignment) zugeordnet sind.** In Test-Org musste die PSA von `SCRUM359_NewsletterConsent` zuerst entfernt werden; erst danach wurde der destructive Deploy fertig (10/10, `0AfWU00000dzGiv0AE`, completed 12:01:21 UTC). Das Manifest enthält die PS — sie löscht nur sauber, wenn die Zuweisungen vorher weg sind.
4. **AC-Verifikation:** Feld-SOQL schlägt fehl (`No such column`), `SCRUM359_NewsletterConsent`-Query = 0 Zeilen, PSA = 0; **Neusystem intakt:** 3× SCRUM531-PS-Zuweisungen unverändert, Report `00OWU00000SFnRh2AL` läuft, Batch `08eWU00000wyjiW` WAITING, alle 5 Consent-Felder + 2 neue VRs vorhanden.

### Phase 3 — Prod-Org (nach Test-Org-Verifikation + PO-Freigabe)
1. Legacy-Zähler bei Laufzeit **neu verifizieren = 0** (Ticket-Pflicht; 16.12. war 0).
2. **Vorbedingung — die 2 PS-Zuweisungen zuerst entfernen (aus der Phase-2-Ausführung 16.12.):** Salesforce **verweigert die Löschung eines Permission Sets, dem noch Zuweisungen zugeordnet sind** — ein Deploy kaskadiert sie nicht weg (siehe Phase 2 Schritt 3). `SCRUM359_NewsletterConsent` hat in Prod **2 Zuweisungen (devops-agent, Meerwais)** (SOQL `PermissionSetAssignment`, §3). Der USER muss sie **vor** dem destruktiven Deploy entfernen (Setup → Permission Sets → `SCRUM359_NewsletterConsent` → Zuweisungen löschen). *Die frühere Formulierung hier („PS-Löschung nimmt die 2 Zuweisungen mit") war falsch — korrigiert nach der Test-Org-Ausführung.* Das Entfernen der 2 Zuweisungen betrifft nur ein Legacy-Feld, das es nicht mehr gibt → keine funktionale Auswirkung.
3. **Löschung (USER):** identisches Manifest + Layout-Redeploy — die PS-Komponente löscht jetzt sauber, da die Zuweisungen entfernt sind. 0 Datensätze → kein Datenverlust, kein Export nötig. **Der Deploy muss die aktualisierte `SCRUM453ContactLeftTest.cls` (Phase-1-Stand, ohne Legacy-Referenzen) mit enthalten [Lehre 2, Phase-3-Ausführung 16.12.]:** die Prod-Kopie der Testklasse (Stand 09.12.) referenzierte noch `NewsletterConsent__c`/`ConsentDate__c` und war nach der Feld-Löschung nicht mehr kompilierbar — der destruktive Deploy scheiterte daher im Dry-Run. Der erste Prod-Versuch genau daran; der erfolgreiche Lauf (`0Afg500000Hr5cTCAR`, 11/11 Komponenten, 13/13 Tests) brachte die Testklasse im selben Deploy mit. **Verallgemeinerung für künftige Retirements:** Vor einem destruktiven Deploy, der Feld X löscht, muss jedes Apex im Ziel-Org, das X referenziert (insbesondere Testklassen), bereits aktualisiert im Ziel-Org sein. Ein repo-seitiges Test-Update, das nur in die Test-Org gelangt (Phasen-Modell), lässt Prod mit der veralteten Version zurück und blockiert die Löschung.
4. **AC-Verifikation:** wie Phase 2 Schritt 4 (Prod-IDs: Report `00Og5000009XlpNEAS`, Batch `08eg500000RVwJkAAL`).

### Rollback
- **Metadaten:** `git revert` des Retirement-Commits + Redeploy aus der Repo-Historie (alle Artefakte sind in der Historie).
- **Daten (nur Test-Org):** Feld neu anlegen + 4 Datensätze aus dem Export-CSV (§4) wiederherstellen — der Export ist die Restore-Quelle.
- **Prod:** kein Daten-Rollback nötig (0 Datensätze).

### Veto-Fenster
User-Veto bleibt bis zur Ausführung einer Löschung gültig (PO 24643). PO-Freigabe = Ausführungstrigger; das Veto bleibt bis dahin ausübbar.

## 6. AC-Mapping (Ticket)

| AC | Beleg im Plan |
|---|---|
| AC1 Enumeration pro Org dokumentiert | §3-Tabelle (alle Kategorien, beide Orgs, Messwege benannt) + Jira-Kommentar |
| AC2 Test-Org-Export existiert vor Löschung | §4 — ausgeführt 16.12., Pfad + SHA256 + 4 IDs |
| AC3 Artefakte nach Cleanup in beiden Orgs absent | Phase 2/3 Verifikation: Feld-Query schlägt fehl + Alt-PS-Query = 0 |
| AC4 Neusystem in beiden Orgs intakt | Phase 2/3 Verifikation: PSA, Report, Batch, Felder, VRs |

## 7. Open Decisions (PO)

- [ ] **1. Plan-Freigabe** — Gate für jede Löschung (PO 24656).
- [ ] **2. Executor der Phase-2-Daten-Schritte** (SCRUM314-Chirurgie + 4 Datensätze auf `Keine_Einwilligung`): DevOps oder Developer?
- [ ] **3. SCRUM314-Drift-Remediation** (Test-Org-PS 41 vs. Repo 2 Einträge): eigenes Hygiene-Ticket oder nurdokumentiert lassen? Empfehlung: Retirement entfernt chirurgisch nur die 2 Consent-Einträge; Drift-Abgleich separater Beschluss.
- [ ] **4. GoLive-Retirement bestätigen:** Löschung von `MarketingConsentGoLive` + Test empfohlen (one-shot ausgeführt, keine Caller, nach Feld-Löschung nicht kompilierbar; `migrateLegacy()` eingefroren + obsolet).
