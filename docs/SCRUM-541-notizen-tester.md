# SCRUM-541 Notizen — Tester-Stand

Alle Werte gemessen 2026-12-19. Worktree `../wt-541`, Branch
`feature/SCRUM-541-method-column` @ `ba4d902`. Org: Test-Org
(`devops-agent@cline.test`, Default-Org per `sf org list`).

## Org-Messwerte (heute, read-only + 2 Fixtures)

- Test-Org Kontakte gesamt: **694** (`SELECT COUNT() FROM Contact`).
- Test-Org Kontakte mit Wert: **3** — `003WU00001ukzVxYAI` Email,
  `003WU00001ukzXZYAY` Phone, `003WU00001ukzZBYAY` Letter
  (LastName `TEST-SCRUM-470-AC2/AC4/AC5-1795369957`). Deckt Architect- und
  PO-Zählung.
- Die drei 470-Fixtures stehen NICHT auf Seite 1 der View (LastName `TEST-…`
  sortiert weit hinten) — gemessen per DOM-Read der gerenderten Seite.
  Damit ist ⚠️-2 (Pagination) bestätigt.
- AllContacts sortiert standardmässig **LastName aufsteigend**
  (`aria-sort` / Header-Text „Sorted Ascending"). Fixtures mit LastName
  `AAA-…` / `AAB-…` landen damit auf Seite 1 (Zeile 4 und 5 von 15) —
  das ist die Nachweis-Methode für ⚠️-2.
- Aktive User in Test-Org: **11** — 2× System Administrator
  (meerwais.osmani, devops-agent@cline.test), Analytics Cloud Integration/Security
  User, Chatter Free, 3× Standard Platform User, 3× System-Ohne-Profil.
  **Kein** eingeschränkter UI-Login-User mit bekannten Credentials →
  UI-Negativ-Nachweis (⚠️-1) bleibt org-seitig offen.

## DOM-Befund List View (gemessen, Probe `probe541*.cjs`, 2026-12-19)

- Die View ist eine `grid` mit Name **„All Contacts"** — NICHT eine `table`.
  `document.querySelectorAll('th'/'tbody tr')` liefert **0** Treffer;
  `getByRole('grid')` / `getByRole('row')` funktioniert.
- 15 Zeilen gerendert (1 Header-Row + 14 Datenzeilen), 8 Spalten:
  `[checkbox, Last Name, First Name, Account Name, Email,
  Bevorzugte Kontaktsprache, Favorit Kontaktmethod, Action]`.
- **AC1 belegt:** `columnheader "Favorit Kontaktmethod"` ist gerendert, mit
  `button "Sort by: Favorit Kontaktmethod"`.
- Zell-Locator (geprobt, genau einer): innerhalb der Zeile
  `getByRole('gridcell', { name: /Favorit Kontaktmethod/ })` → `innerText`.
  Zeile selbst über den LastName-Link finden.
- **Zell-Rendering (⚠️-3, beobachtet, NICHT umgebogen):** gespeichert
  `Preferred_Contact_Method__c = Phone`, die Zelle rendert **`telefon`**
  — also das VALUE-LABEL aus dem Feld-Metadatenfile, nicht den stored Value.
  Leerer Wert → `innerText === ""` (geprüft an Fixture `AAB-…`).
  AC2 „matching the record read-back" = Wert↔Datensatz-Korrespondenz;
  das Label ist Plattform-Verhalten, AC3 verbietet das Umbiegen.

## Fixture-Handling

- Spec se edt zwei eigene Fixtures (LastName `AAA-SCRUM541-AC2-<ts>` mit Wert
  `Phone`, `AAB-SCRUM541-AC3-<ts>` ohne Wert) und löscht sie in `afterAll`
  mit Re-Messung — Haus-Regel 515/497: eine Spec darf keine Org-Datensätze
  hinterlassen.
- **AC5-Zählung:** vor dem Lauf 3 befüllte Kontakte; die Spec bringt
  temporär 1 dazu und muss danach wieder auf 3 kommen.

## Werkzeug-Befunde

- `sf data create record -s Contact -v "A=x" -v "B=y"` →
  **„Flag --values can only be specified once"**. Richtig: EIN `-v` mit
  Leerzeichen-getrennten Paaren: `-v "LastName=X Preferred_Contact_Method__c=Phone"`.
- `sf data query … SELECT Profile.Name, UserLicense.Name FROM User` →
  Query-Fehler (kein `result`-Zweig); `Profile.Name` allein funktioniert.
- `scripts/probe-locators.js` wartet auf `.slds-global-header` und läuft auf
  dieser View in den Timeout — für Listen-Views eigene Probe schreiben.
- `npm run test:e2e:smoke` aus dem Worktree: 2/2 grün (23 s), Session frisch.

## Stand

- AC1/AC2/AC3 UI-seitig belegbar (Locator + Rendering gemessen).
- AC4: Mechanismus = Feld-FLS (ADR-5). UI-Negativ ohne eingeschränkten
  Login-User nicht möglich → Nachweis über den bestehenden
  `SCRUM470PreferredContactMethodFlsTest` (runAs) + Re-Run als Regression.
- AC5: Diff-Umfang (nur ListView-Datei + Manifest + Doku) + Vor-/Nach-Zählung.
