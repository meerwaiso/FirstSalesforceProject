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

## Tester-Ergebnis (2026-12-19, Lauf aus Worktree `../wt-541`)

- **E2E `tests/e2e/SCRUM-541-allcontacts-method-column.spec.ts`: 2/2 passed (39,5 s).**
  AC1+AC2 in einem Test, AC3 in zweitem. `afterAll` löscht beide Fixtures und
  misst nach: 0 Leftovers, befüllte Kontakte wieder 3, Kontakte gesamt 694.
- **Regression 515 (Schwesterspalte, dieselbe Datei): 2/2 passed (25,5 s).**
  Smoke vorher: 2/2 passed (23,2 s).
- **Apex-Regression `SCRUM470PreferredContactMethodFlsTest` +
  `SCRUM470PreferredContactMethodTest`: 11/11 Pass, 0 Fail, 8,3 s**
  (Run `707WU00001baHHq`, gelesen per `sf apex get test --test-run-id`).
  AC4-Mechanismus damit echt belegt: `withoutPS_field_not_readable` Pass (593 ms),
  `precondition_contact_object_access` Pass (801 ms) — der Negativ-Lauf ist nicht
  aus CRUD-Mangel grün, sondern aus FLS.
- **AC2-Nachweis-Methode (⚠️-2 gelöst):** Fixture-LastName so gewählt, dass es vor
  den Bestand sortiert (`AAA-…` / `AAB-…`, View sortiert LastName aufsteigend) —
  beide Fixtures landen auf Seite 1 (Zeile 4 und 5 von 15). Die drei 470-Fixtures
  (`TEST-…`) stehen dort nicht.
- **Zell-Rendering (⚠️-3, beobachtet):** gespeichert `Phone` → Zelle rendert
  **`telefon`** (das VALUE-LABEL aus der Feld-Metadatenfile). Leer → `""`.
  Kein Defekt, Plattform-Verhalten; im Report benannt, nichts umgebogen.
- **AC4 UI-Ebene: NOT COVERED.** Test-Org hat keinen eingeschränkten UI-Login-User
  (11 aktive User gemessen: 2× SysAdmin, Integrations-/System-User, 3× Standard
  Platform User — keiner mit nutzbaren Credentials für eine zweite Session).
  Nachweis läuft über den Apex-runAs-Test; ein UI-Zweiter-Session-Nachweis wäre
  ein Org-Schritt (⚠️-1, Owner-Entscheidung).
- **Zwei Locator-Funde, die den ersten Lauf rot machten (beide gemessen, nicht geraten):**
  1. Das `<th role="columnheader">` der View hat boundingBox **height 0** →
     Playwright meldet `visible=false`, obwohl der Header Inhalt rendert.
     Warten/asservieren auf den **Sort-Button** im Header, nicht auf das `th`.
  2. `record-page.ts::startInlineEdit` verlangt genau EIN Element mit dem
     Feld-Label — eine **Picklist** rendert BUTTON[role=combobox] + versteckte
     LISTBOX, beide mit demselben aria-label (2 Treffer). Das 515-Muster
     (`getByLabel(...).nth(0)`) gilt, `startInlineEdit` nicht.
- **CI:** Head `31686ad` (nach Push) → Run `50476612739` lief an; der Merge-Gate-
  Befund (alle drei Checks grün auf dem gemergten Head) bleibt DevOps-Item.

