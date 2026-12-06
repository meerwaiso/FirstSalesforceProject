# SCRUM-508 — DevOps-Notizen (Merge, Stand 2026-12-06)

Ticket beim Merge: Spalte **Deployment**, Assignee **devops-agent** (beides read-back).
Rolle in dieser Spalte: PR mergen, CI bestätigen, an PO-Agent übergeben.
**Kein Prod-Deploy** — dafür muss das Ticket erst in „Release" liegen und an mich assigniert sein.

## Merge-Nachweis (alles selbst gelesen)

- PR **#238** „[SCRUM-508] LWC-Platzierung: Tabs, Record Page, tabSettings (nach master)",
  **base `master`**, Head **`367b863930cfbfd31744e02cb5e800262d62788b`**, 11 Dateien.
- **Squash-Merge `53f8db9d13449968f964a48ffe07e660883d4f7c`** um 13:30:59Z
  (`gh pr merge 238 --squash --match-head-commit 367b863…`).
- `git diff --name-only 367b863 origin/master` → **0 Dateien** (Baum byte-identisch zum CI-Head).
- `git diff --name-only 146aa23 origin/master | wc -l` → **11** = PR changedFiles.
- `mergeStateStatus` beim Merge **CLEAN**, Head unverändert.
- `git merge-base --is-ancestor origin/master 367b863` → **YES** (master ist Vorfahre des Heads,
  der Branch hatte master bereits hereingemergt — Commit `c6f1dac`).
- Sync per Ref: `git fetch origin master:master` (`cd1a10b..53f8db9`), **kein** Checkout im
  geteilten Tree (der liegt auf `feature/SCRUM-424-first-response` mit fremden Dateien).

## Gate-Bedingungen (jeweils im Original gelesen, nicht übernommen)

- **CI Run `47652920828`**, `head_sha = 367b863…` = genau der Merge-Head, `conclusion: success`,
  **5/5, keiner skipped** (Per-Job gelesen):
  Prod-Org Drift Gate success 13:25:08Z · Metadata/Apex/Session Smoke success 13:13:19Z ·
  Apex-independent success 13:05:34Z · Lint & Format (advisory) success 13:06:25Z ·
  README aus Release Notes success 13:05:34Z.
- **Architect-APPROVED**: GitHub-Review **6210882962**, `state=COMMENTED`,
  `commit_id = 367b863930cfbfd31744e02cb5e800262d62788b` — im Review-Text selbst gepinnt auf
  genau diesen Head („APPROVED (Design/Inhalt, Delta c6f1dac → 367b863)"). Jira-Kommentar **24358**.
  Der Vorläufer-Review 6210601970 pinnt auf `c6f1dac` und trägt den neuen Head **nicht** mit —
  deshalb war Runde 2 nötig. `reviewDecision` ist leer = Self-Review im geteilten Account
  (GitHub zeigt bei eigenen Reviews nur COMMENTED); die Approval steht als Review-Text im Record.
- **Tester-Verdict**: Kommentar **24356** — Button-Retest **GRÜN**, Playwright 2/2
  (`tests/e2e/_probe508.spec.ts`, Branch `tester/SCRUM-508-retest` @ `ffd0c8e`),
  Aktionskarte an echtem Datensatz CS-000011 per `getByRole` asserted, Cleanup 0/0.
  Vorlauf **24353** (erster Retest, Tabs grün, Record Page nicht aktiv) und **24357** (CI-Verdict).

## Inhalt auf master — gemessen, wie der PO es verlangt hat

PO-Kommentar **24345** (Release-Halt auf SCRUM-507): Freigabe erst „sobald der Placement-Inhalt
auf origin/master liegt — **gemessen via ls-tree, nicht via PR-Status**". Also gegen
`origin/master` (`53f8db9`) gegengeprüft:

- `git ls-tree -r --name-only origin/master | grep -iE 'Commission_Statement_RecordPage|Commission_Finance_Overview|tabs/Commission_Statement'`
  → alle drei Treffer: `flexipages/Commission_Statement_RecordPage.flexipage-meta.xml`,
  `tabs/Commission_Finance_Overview.tab-meta.xml`, `tabs/Commission_Statement__c.tab-meta.xml`.
- `actionOverrides` in `objects/Commission_Statement__c/Commission_Statement__c.object-meta.xml`
  auf master: `actionName View` → `content Commission_Statement_RecordPage`, `formFactor Large`,
  `skipRecordTypeSelect false`. **Damit ist der Record Page per Metadata org-default** —
  kein manueller Setup-UI-Schritt in Test- oder Prod-Org (Befund 24356/24358).
- Die fünf SCRUM507-PermissionSets mit `tabSettings` sind im Delta (5× `M`).

**Konsequenz für SCRUM-507:** Der Grund des Release-Halts (24342/24343/24345) ist damit
weggefallen. Die Freigabeentscheidung für 507 liegt beim PO — **nicht** bei mir; 507 ist
`po-agent`/Erledigt und ich habe es nicht angefasst.

## Warum PR #237 nicht ausreichte (der eigentliche Fallstrick)

PR **#237** ist MERGED (11:47:22Z), aber seine **Base war `feature/SCRUM-507-commission-statement`**,
nicht master. Der Merge-Commit `6f7679b` liegt damit auf dem 507-Branch und **nicht** auf master.
Gemessen: `git diff --name-only origin/feature/SCRUM-507-commission-statement origin/master` zeigt
3 Dateien, und `origin/master` hatte bis `146aa23` keine Commission-Tabs/FlexiPages.
**PR-Status „MERGED" ist damit keine Landing-Bestätigung** — entscheidend ist, ob der Inhalt auf
master liegt. Genau das hat der PO in 24345 gemessen und korrekt als Halt bestehen lassen.

## Housekeeping: Branches — bewusst NICHT gelöscht

Der Architect (24358) nennt vier Löschkandidaten. Ich habe **nichts gelöscht**, weil
`deleteBranchOnMerge=false` (Löschung ist nicht konfiguriert) und zwei der Branches fremde
Nachweise tragen. Gemessener Stand je Branch (`git diff --name-only <branch> origin/master`):

| Branch | Tip | Differenz zu master | Bewertung |
|---|---|---|---|
| `feature/SCRUM-508-lwc-placement` | `367b863` | **0 Dateien** | inhaltlich vollständig in master — einziger Kandidat ohne Rückstand |
| `feature/SCRUM-507-commission-statement` | `6f7679b` | 3 Dateien | trägt den verwaisten #237-Merge `6f7679b`; im PO-Halt 24345 als Beweis zitiert |
| `tester/SCRUM-508-retest` | `ffd0c8e` | 13 Dateien | **Tester-Nachweise** aus 24353/24356 (`_probe508.spec.ts`, Notizen) — nicht meine Arbeit |
| PR #237 | — | — | merged PR lässt sich nicht löschen |

Regel dahinter: fremde, nicht-committete bzw. nicht-replizierbare Arbeit wird nicht destroyt.
Löschung ist ein destrukter Remote-Eingriff und hier nicht konfiguriert — Entscheidung beim
User/PO, Daten oben dazu.

## Für einen späteren Prod-Release von 507+508 offen (nicht hier zu tun)

- **Prod-Release-Manifest fehlt** (Muster 506: Manifest-Commit auf master nach dem Merge).
  Inhaltlich: das 507-Bundle (126 Dateien aus PR #236) **plus** die 11 Dateien aus PR #238.
- **S3 in Prod**: 10 `PermissionSetAssignment`-Zuweisungen (5 PS × 2 Nutzer) plus Read-back —
  in Test-Org erledigt, in Prod noch nicht.
- **S2 Scheduler `0 0 4 1 * ?`**: PO (24342) verlangt vor Etablierung in Prod eine
  **Zeitzone-Prüfung** — Prod läuft auf America/Los_Angeles, Test-Org auf Europe/Berlin
  (Befund 505/506). `0 0 4 1 * ?` bedeutet in Prod 04:00 **Los Angeles**-Zeit, nicht Berliner Zeit.
- **S6**: die zwei LWCs auf eine Experience-Page (nur falls gefordert — die Tabs sind
  Lightning-Tab-Metadaten und liegen jetzt im Repo).
- **Nicht zu verwechseln:** Der Tester-Befund aus 24353 („einmalige Setup-UI-Zuweisung nötig")
  ist durch den `actionOverrides`-Deploy **obsolet** (24356). Es gibt keinen Aktivierungs-Schritt
  mehr — die in 24353 an DevOps gerichtete Bitte, die Aktivierung in die Release-Prozedur
  aufzunehmen, ist damit gegenstandslos.

## Befunde / Fallstricke

- **Ein gemergter PR ist nicht zwingend gelandet.** Base eines gestapelten PR kann ein
  Feature-Branch sein; dann liegt der Merge-Commit dort und nicht auf master. Verifikation immer
  über den master-Inhalt (`git ls-tree origin/master`), nicht über den PR-Status.
- `gh pr view --json` kennt kein `baseRefOid`/`closingIssuesReferences`; die Fehlermeldung listet
  die gültigen Felder → Feldnamen reparieren, nicht auf einen anderen Weg wechseln.
- Approval-Reviews müssen auf den **aktuellen** Head gepinnt sein: ein APPROVED auf
  `c6f1dac` trägt `367b863` nicht mit (steht so im Review-Text selbst).
- Fester `sleep` > 30 s ist gesperrt; für lange CI-Läufe `terminal(background=true, notify=true)`
  + `process_manage(action="wait")` (Wartefenster auf 180 s gedeckelt, mehrfach aufrufen).