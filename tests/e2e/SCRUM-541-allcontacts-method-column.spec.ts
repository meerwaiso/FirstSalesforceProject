import { test, expect, type Page } from '@playwright/test';
import { execSync } from 'node:child_process';
import { openRecordDetails, expectFieldVisible } from './record-page';

/**
 * [SCRUM-541] Spalte „Favorit Kontaktmethod" in der List View AllContacts — UI-Tests.
 *
 * Delta des Tickets: EINE `<columns>`-Zeile in AllContacts.listView-meta.xml, gebunden an
 * das bestehende 470-Feld Contact.Preferred_Contact_Method__c. Kein Feld, kein Permission
 * Set, kein Layout, keine Automation (Spec docs/SCRUM-541-design.md).
 *
 * AC1 (Spalte existiert):       Spaltenheader in der View gerendert.
 * AC2 (Wert wird gezeigt):      Fixture MIT Wert — Zelle zeigt ihn, Datensatz-Read-back
 *                               stimmt überein. Pagination-Problem (Spec ⚠️-2): die View
 *                               sortiert LastName aufsteigend und rendert 14 Zeilen, die
 *                               drei 470-Fixtures (TEST-…) stehen damit nicht auf Seite 1
 *                               (gemessen 2026-12-19). Nachweis-Methode: eigener Fixture
 *                               mit LastName, das vor den Bestand sortiert (AAA-…).
 * AC3 (leer = keine Präferenz): Fixture OHNE Wert — Zelle bleibt leer, kein erfundener
 *                               Display-Wert; Datensatz öffnet sich und das Feld bleibt
 *                               editierbar (Inline-Edit → Wert → Save → Reload).
 * AC4 (Negativ-Zugriff):        NICHT hier — Test-Org hat keinen eingeschränkten UI-Login-
 *                               User (11 aktive User gemessen, davon 2 SysAdm +
 *                               Integrations-/System-User; Spec ⚠️-1). Nachweis läuft über
 *                               den bestehenden SCRUM470PreferredContactMethodFlsTest
 *                               (System.runAs, echtes Org-Verhalten) als Regression.
 * AC5 (nichts sonst ändert):    Zählung der befüllten Kontakte vor und nach dem Lauf —
 *                               die Spec bringt temporär genau EINE(n) Wert-Datensatz
 *                               dazu und muss den Bestand danach wiederherstellen.
 *
 * ZELL-RENDERING (Spec ⚠️-3, beobachtet 2026-12-19, nicht umgebogen): gespeichert wird
 * der Picklist-value `Phone`, die Zelle rendert das VALUE-LABEL `telefon` (Feld-Metadaten:
 * Phone→telefon, Email→email, Letter→Letter). AC2 „matching the record read-back" ist die
 * Wert↔Datensatz-Korrespondenz; AC3 verbietet, hier einen anderen Display-Wert zu erfinden.
 *
 * DOM-Form (geprobt, nicht geraten): die View ist eine `grid` mit dem Namen
 * „All Contacts" — KEINE `table`, `th`/`tbody tr` liefern 0 Treffer. Zeilen über
 * `getByRole('row')`, die Wert-Zelle über `getByRole('gridcell', {name:/…/})`.
 *
 * Seed/Cleanup: zwei eigene Fixtures via sf-CLI, Unique-Tag; afterAll löscht sie und misst
 * den COUNT() erneut (Spec darf keine Org-Datensätze hinterlassen — Haus 515/497).
 */

const FIELD_LABEL = 'Favorit Kontaktmethod';
const FIELD_API = 'Preferred_Contact_Method__c';
const LIST_VIEW_URL = '/lightning/o/Contact/list?filterName=AllContacts';
const GRID_NAME = 'All Contacts';

/** stored Picklist-value -> das Label, das die Zelle rendert (Feld-Metadaten, gemessen) */
const RENDERED_LABEL: Record<string, string> = { Phone: 'telefon', Email: 'email', Letter: 'Letter' };

function sfJson(command: string): any {
  const raw = execSync(command, { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}

function sfQuery(soql: string): any {
  // SOQL-Literale single-quoted; der Query-String geht als ein Argument.
  return sfJson(`sf data query -o Test-Org --json -q ${JSON.stringify(soql)}`).result;
}

function countValuedContacts(): number {
  const res = sfQuery(`SELECT COUNT() FROM Contact WHERE ${FIELD_API} != null`);
  return res.totalSize;
}

function readBack(contactId: string): string | null {
  const res = sfQuery(`SELECT ${FIELD_API} FROM Contact WHERE Id = '${contactId}'`);
  if (res.totalSize !== 1) throw new Error(`Read-back liefert ${res.totalSize} Zeilen für ${contactId}`);
  return res.records[0][FIELD_API] ?? null;
}

/** List View öffnen und auf das Grid warten (networkidle ist auf Lightning verboten). */
async function openListView(page: Page) {
  await page.goto(LIST_VIEW_URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.getByRole('grid', { name: GRID_NAME }).waitFor({ state: 'visible', timeout: 60000 });
  // GEMESSEN 2026-12-19 (Probe): das `<th role="columnheader">` dieser View hat
  // boundingBox height 0 — Playwright meldet es deshalb als hidden, obwohl der
  // Header Inhalt rendert. Sichtbares Merkmal der Spalte ist der Sort-Button im
  // Header ("Sort by: Favorit Kontaktmethod"). Auf ihn warten, nicht aufs th.
  await page
    .getByRole('button', { name: new RegExp(`Sort by: ${FIELD_LABEL}`) })
    .first()
    .waitFor({ state: 'visible', timeout: 60000 });
}

/** Die Zeile eines Kontakts über seinen LastName-Link finden. */
function rowByLastName(page: Page, lastName: string) {
  return page.getByRole('grid', { name: GRID_NAME }).getByRole('row').filter({
    has: page.getByRole('link', { name: lastName, exact: true }),
  });
}

/** Die Wert-Zelle einer Zeile — genau ein Treffer, sonst ist es ein Locator-Defekt. */
async function methodCell(page: Page, lastName: string) {
  const row = rowByLastName(page, lastName).first();
  await expect(row, `Zeile für "${lastName}" nicht in der gerenderten List View`).toHaveCount(1, { timeout: 30000 });
  const cell = row.getByRole('gridcell', { name: new RegExp(FIELD_LABEL) });
  await expect(cell, `Zelle "${FIELD_LABEL}" in Zeile "${lastName}" nicht gefunden`).toHaveCount(1, { timeout: 15000 });
  return cell;
}

let contactWithVal = '';
let contactEmpty = '';
let valuedBefore = 0;
const tag = `SCRUM541E2E${Date.now()}`;
const lastNameWithVal = `AAA-SCRUM541-AC2-${tag}`;
const lastNameEmpty = `AAB-SCRUM541-AC3-${tag}`;

test.beforeAll(() => {
  valuedBefore = countValuedContacts();
  // EIN -v-Flag, Leerzeichen-getrennte Paare (zwei -v -> "Flag --values can only be specified once").
  const a = sfJson(
    `sf data create record -s Contact -v ${JSON.stringify(`LastName=${lastNameWithVal} ${FIELD_API}=Phone`)} --target-org Test-Org --json`
  );
  contactWithVal = a.result?.id ?? '';
  if (!contactWithVal) throw new Error(`Seed (mit Wert) fehlgeschlagen: ${JSON.stringify(a).slice(0, 300)}`);

  const b = sfJson(`sf data create record -s Contact -v ${JSON.stringify(`LastName=${lastNameEmpty}`)} --target-org Test-Org --json`);
  contactEmpty = b.result?.id ?? '';
  if (!contactEmpty) throw new Error(`Seed (ohne Wert) fehlgeschlagen: ${JSON.stringify(b).slice(0, 300)}`);

  // Der Seed muss den AC2-Nachweis überhaupt liefern: Wert != null ANDERES Label als leer.
  if (readBack(contactWithVal) !== 'Phone') throw new Error(`Fixture ${contactWithVal} hat keinen Wert Phone`);
  if (readBack(contactEmpty) !== null) throw new Error(`Fixture ${contactEmpty} sollte leer sein`);
});

test.afterAll(() => {
  if (!contactWithVal) return;
  sfJson(`sf data delete record -s Contact -i ${contactWithVal} --target-org Test-Org --json`);
  if (contactEmpty) sfJson(`sf data delete record -s Contact -i ${contactEmpty} --target-org Test-Org --json`);

  // AC5: der Bestand an befüllten Kontakten ist unverändert — die Spec hat nichts hinterlassen.
  const valuedAfter = countValuedContacts();
  expect(valuedAfter, `AC5: befüllte Kontakte nach Cleanup ≠ vor dem Lauf (${valuedBefore})`).toBe(valuedBefore);

  const left = sfQuery(`SELECT Id FROM Contact WHERE LastName LIKE '%${tag}%'`);
  expect(left.totalSize, 'Fixture-Kontakte nach Cleanup noch in der Org').toBe(0);
});

test.describe('[SCRUM-541] Favorit-Kontaktmethod-Spalte in AllContacts', () => {
  test.setTimeout(240000);

  test('AC1+AC2: Spalte gerendert, Fixture-Wert in der Zelle gleich dem Datensatz-Read-back', async ({ page }) => {
    await openListView(page);

    // AC1: der Spaltenheader existiert — nicht überspringbar, fehlt er, ist das der Fehler.
    // Das <th> selbst hat height 0 (gemessen, Probe 2026-12-19) und ist für Playwright
    // damit "hidden"; belegt wird die Spalte über (a) den im Grid verankerten
    // columnheader und (b) dessen sichtbar gerenderten Sort-Button.
    const header = page
      .getByRole('grid', { name: GRID_NAME })
      .getByRole('columnheader', { name: new RegExp(FIELD_LABEL) });
    await expect(header, `Spaltenheader "${FIELD_LABEL}" fehlt im Grid ${GRID_NAME}`).toHaveCount(1, { timeout: 30000 });
    const sortBtn = page.getByRole('button', { name: new RegExp(`Sort by: ${FIELD_LABEL}`) });
    await expect(sortBtn, `Sort-Button der Spalte "${FIELD_LABEL}" nicht gerendert`).toBeVisible({ timeout: 30000 });

    // AC2: Zellenwert == Label des gespeicherten Wertes (Phone -> telefon), Read-back davor.
    const stored = readBack(contactWithVal);
    expect(stored, 'AC2: Datensatz-Read-back vor der UI-Assertion').toBe('Phone');

    const cell = await methodCell(page, lastNameWithVal);
    const rendered = (await cell.innerText()).replace(/\s+/g, ' ').trim();
    expect(
      rendered,
      `AC2: Zelle zeigt "${rendered}", erwartet das Label "${RENDERED_LABEL[stored!]}" für den gespeicherten Wert "${stored}"`
    ).toBe(RENDERED_LABEL[stored!]);

    test.info().annotations.push({
      type: 'observed',
      description: `AC1: columnheader "${FIELD_LABEL}" + Sort-Button gerendert. ` +
        `AC2: ${contactWithVal} gespeichert="${stored}", Zelle rendert="${rendered}" (Label, Spec ⚠️-3).`,
    });
  });

  test('AC3: leerer Wert rendert leer, Datensatz öffnet sich und das Feld bleibt editierbar', async ({ page }) => {
    await openListView(page);

    // AC3 (Zelle leer): kein Display-Wert erfunden.
    const cell = await methodCell(page, lastNameEmpty);
    const rendered = (await cell.innerText()).replace(/\s+/g, ' ').trim();
    expect(rendered, `AC3: leere Zelle zeigt "${rendered}" — es darf kein Display-Wert erscheinen`).toBe('');

    // AC3 (Datensatz öffnet sich + editierbar): Inline-Edit → Wert → Save → Reload.
    await openRecordDetails(page, `/lightning/r/Contact/${contactEmpty}/view`);
    await expectFieldVisible(page, FIELD_LABEL);

    // GEMESSEN 2026-12-19 (Probe): record-page.ts::startInlineEdit verlangt genau EIN
    // Element mit dem Feld-label — eine PICKLIST rendert aber BUTTON[role=combobox]
    // UND eine versteckte LISTBOX, beide mit demselben aria-label (2 Treffer, Haus-
    // muster SCRUM-515/430). Deshalb hier das 515-Muster: nth(0) = der Button.
    const editBtn = page.getByRole('button', { name: `Edit ${FIELD_LABEL}` });
    await expect(editBtn, `"Edit ${FIELD_LABEL}"-Button nicht gefunden — Feld nicht editierbar?`).toBeVisible({ timeout: 15000 });
    await editBtn.click();

    const combobox = page.getByLabel(FIELD_LABEL, { exact: true }).nth(0);
    await expect(combobox, 'Picklist-Combobox nach Edit-Klick nicht sichtbar').toBeVisible({ timeout: 15000 });
    await expect(combobox, 'Picklist-Combobox bleibt disabled').toBeEnabled({ timeout: 15000 });
    await combobox.click();

    await page.getByRole('option', { name: 'Letter', exact: true }).first().click();
    const save = page.getByRole('button', { name: 'Save', exact: true });
    await expect(save, 'Save-Button nach Picklist-Auswahl nicht sichtbar').toBeVisible({ timeout: 15000 });
    await save.click();
    await expect(page, 'Nach Save nicht zurück auf /view').toHaveURL(/\/view$/, { timeout: 30000 });

    await openRecordDetails(page, `/lightning/r/Contact/${contactEmpty}/view`);
    const panel = page.getByRole('tabpanel', { name: 'Details', exact: true });
    await expect(
      panel.getByText('Letter', { exact: true }).first(),
      'Wert "Letter" nach Reload nicht auf der Details-Seite — Speichern fehlgeschlagen?'
    ).toBeVisible({ timeout: 15000 });

    test.info().annotations.push({
      type: 'observed',
      description: `AC3: ${contactEmpty} ohne Wert -> Zelle leer; Record öffnet, ` +
        `Inline-Edit Letter -> Save -> Reload persistiert.`,
    });
  });
});
