import { test, expect, type Page } from '@playwright/test';
import { execSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { openRecordDetails, expectFieldVisible, startInlineEdit } from './record-page';

/**
 * [SCRUM-573] Contact.Pronunciation_Hint__c ("Aussprache-Hinweis", Text 80,
 * optional) — UI-Tests gegen Test-Org.
 *
 * Akzeptanzkriterien (Jira SCRUM-573):
 *   AC1: Feld auf der Kontaktseite beim Namen sichtbar, ohne Extra-Navigation
 *   AC2: Wert eingaehn/ändern + speichern -> persistiert (Reload), für
 *        andere Nutzer mit Kontakt-Zugriff sichtbar (Sharing unveraendert)
 *   AC3: leeres Feld -> Speichern erfolgreich (optional)
 *   AC4: Freitext jeder Form wird nicht validiert/abgelehnt
 *   AC5: Nutzer ohne Kontakt-Zugriff sehen/editieren das Feld nicht
 *        -> NEGATIV-NACHWEIS via Apex System.runAs() in
 *        SCRUM573PronunciationHintFlsTest.cls (Developer Artefakt, 2/2
 *        Lizenzen der Org sind Admins — kein zweiter UI-User moeglich);
 *        hier nur der POSITIV-Pfad gegen echte FLS (Test-User traegt PS).
 *   AC6: bestehende Kontaktseiten/Listen funktionieren unveraendert weiter
 *
 * Fixtures: Apex-Seed tests/e2e/scr573-e2e-seed.apex (delete-first,
 * Account TEST-573-E2E + Contact TEST573Pronunciation). Cleanup in afterAll.
 *
 * Hinweis Lightning-Placement: Das Repo trackt nur Classic-Layouts; ob das
 * Feld auf der Lightning-Record-Seite erscheint, ist Messung, nicht Annahme
 * (Architect-Befund). TC1 misst genau das.
 */
const ORG = 'Test-Org';
const FIX_LASTNAME = 'TEST573Pronunciation';
const FIELD_LABEL = 'Aussprache-Hinweis';
const VALUE_SHORT = 'Shi-VAWN';
const VALUE_FREEFORM = 'Schöne-straße 1/2 <&>"\'üöäß%#';
const VALUE_80 = 'S'.repeat(80);

// --------------------------------------------------------------------------
// sf-CLI-Helfer (Haus-Pattern SCRUM-571/562)
// --------------------------------------------------------------------------
function shell(command: string): string {
  return execSync(command, {
    encoding: 'utf-8',
    timeout: 300000,
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}
function jsonOf(out: string): any {
  const clean = out.replace(/\uFEFF/g, '').replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 300)}`);
  return JSON.parse(clean.slice(start, end + 1));
}
function soql(q: string): any[] {
  const d = jsonOf(shell(`sf data query --query ${JSON.stringify(q)} --target-org ${ORG} --json`));
  if (d.status !== 0) throw new Error(`SOQL-Fehler: ${JSON.stringify(d).slice(0, 300)} — Query: ${q}`);
  return d.result.records;
}

function fixtureContactId(): string {
  const rows = soql(
    `SELECT Id FROM Contact WHERE LastName = '${FIX_LASTNAME}' LIMIT 1`
  );
  if (rows.length !== 1) throw new Error(`Fixture-Contact ${FIX_LASTNAME} nicht gefunden (Seed fehlgeschlagen?)`);
  return rows[0].Id;
}
function storedHint(id: string): string | null {
  const rows = soql(`SELECT Pronunciation_Hint__c FROM Contact WHERE Id = '${id}'`);
  return rows[0].Pronunciation_Hint__c ?? null;
}

/** Wert in das Feld eintragen (Inline-Edit), wie SCRUM-344 typeInto. */
async function typeInto(input: import('@playwright/test').Locator, text: string) {
  await input.scrollIntoViewIfNeeded();
  await input.fill('');
  await input.pressSequentially(text, { delay: 0 });
}

/**
 * Inline-Edit speichern — mit Polling.
 *
 * Der House-Helper saveInlineEdit prüft den Save-Button per nicht-pollendem
 * isVisible(): nach fill() racet das gegen das Render (gemessen TC4,
 * 31.12.2026; Haus-Befund SCRUM-506) und faellt dann auf "Save & New"
 * zurueck, das diese Org nie rendert (Save + Cancel).
 */
async function saveEditPoll(page: Page) {
  const save = page.getByRole('button', { name: 'Save', exact: true });
  await expect(save, 'kein Save-Button nach Inline-Edit sichtbar').toBeVisible({ timeout: 20000 });
  await save.click();
}

/** Gespeicherten Wert im Details-Tab neben dem Feld-Label prüfen (SCRUM-344). */
async function expectFieldSaved(page: Page, value: string) {
  const inDetails = page
    .getByRole('tabpanel', { name: 'Details', exact: true })
    .getByRole('listitem')
    .filter({ hasText: FIELD_LABEL })
    .first()
    .getByText(value, { exact: true });
  await expect(
    inDetails,
    `gespeicherter Wert "${value.slice(0, 40)}…" nicht neben "${FIELD_LABEL}" im Details-Tab sichtbar`
  ).toBeVisible({ timeout: 20000 });
}

test.describe('[SCRUM-573] Pronunciation_Hint__c auf Contact', () => {
  test.setTimeout(300000);
  let contactId: string;
  let contactPath: string;

  test.beforeAll(() => {
    shell(`sf apex run --file tests/e2e/scr573-e2e-seed.apex --target-org ${ORG}`);
    contactId = fixtureContactId();
    contactPath = `/lightning/r/Contact/${contactId}/view`;
  });

  test.afterAll(() => {
    // Cleanup: Fixture-Contact + Account loeschen (Leak-Vermeidung,
    // Kinder vor Eltern). Ein Fehler hier darf den Lauf nicht rot machen.
    try {
      shell(`sf apex run --file tests/e2e/scr573-e2e-clean.apex --target-org ${ORG}`);
    } catch { /* Leak wird gemeldet, nicht der Grund fuer einen roten Lauf */ }
  });

  test('TC1 (AC1): Feld ist auf der Kontaktseite sichtbar', async ({ page }) => {
    await openRecordDetails(page, contactPath);
    await expectFieldVisible(page, FIELD_LABEL);
  });

  test('TC2 (AC2): Wert eingeben, speichern, Reload persistiert', async ({ page }) => {
    await openRecordDetails(page, contactPath);
    await expectFieldVisible(page, FIELD_LABEL);

    const input = await startInlineEdit(page, FIELD_LABEL);
    await typeInto(input, VALUE_SHORT);
    await saveEditPoll(page);
    await expectFieldSaved(page, VALUE_SHORT);

    // Persistenz gegen die Org, nicht nur gegen das DOM: Reload + SOQL.
    await page.reload({ waitUntil: 'domcontentloaded' });
    await openRecordDetails(page, contactPath);
    await expectFieldSaved(page, VALUE_SHORT);
    expect(storedHint(contactId)).toBe(VALUE_SHORT);
  });

  test('TC3 (AC3): leeres Feld — Speichern bleibt erfolgreich (optional)', async ({ page }) => {
    // Vorzustand: Wert aus TC2 kann da sein oder auch nicht — erst setzen,
    // dann leeren, damit der Test unabhaengig von der TC-Reihenfolge laeuft.
    await openRecordDetails(page, contactPath);
    await expectFieldVisible(page, FIELD_LABEL);

    let input = await startInlineEdit(page, FIELD_LABEL);
    await typeInto(input, VALUE_SHORT);
    await saveEditPoll(page);

    await openRecordDetails(page, contactPath);
    input = await startInlineEdit(page, FIELD_LABEL);
    await typeInto(input, '');
    await saveEditPoll(page);

    await page.reload({ waitUntil: 'domcontentloaded' });
    await openRecordDetails(page, contactPath);
    // Kein Fehler-Toast, Seite rendert; Wert ist leer (SOQL ist die Wahrheit).
    expect(storedHint(contactId) ?? '').toBe('');
    await expectFieldVisible(page, FIELD_LABEL);
  });

  test('TC4 (AC4): Freitext jeder Form wird nicht abgelehnt (80 Zeichen)', async ({ page }) => {
    await openRecordDetails(page, contactPath);
    await expectFieldVisible(page, FIELD_LABEL);

    const input = await startInlineEdit(page, FIELD_LABEL);
    await typeInto(input, VALUE_FREEFORM);
    await saveEditPoll(page);
    await expectFieldSaved(page, VALUE_FREEFORM);

    // Obergrenze des Feldes: exakt 80 Zeichen speichern (Length aus Metadaten).
    await openRecordDetails(page, contactPath);
    const input2 = await startInlineEdit(page, FIELD_LABEL);
    await typeInto(input2, VALUE_80);
    await saveEditPoll(page);
    await expectFieldSaved(page, VALUE_80);
    expect(storedHint(contactId)).toBe(VALUE_80);
  });

  test('TC5 (AC6): bestehende Kontaktseite und -liste funktionieren unveraendert', async ({ page }) => {
    // Record-Seite: Standardfelder rendern weiterhin.
    await openRecordDetails(page, contactPath);
    await expect(page.getByText(FIX_LASTNAME).first()).toBeVisible({ timeout: 15000 });

    // Kontakt-List View laedt und rendert Zeilen.
    await page.goto('/lightning/o/Contact/list', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page
      .locator('div.slds-global-header, one-appnav')
      .first()
      .waitFor({ state: 'visible', timeout: 60000 });
    const grid = page.getByRole('grid').first();
    await expect(grid, 'Kontakt-List rendernt kein grid').toBeVisible({ timeout: 30000 });
    // Datenzeilen zaehlen (Header-Zeile hat data-row-key-value="HEADER" und
    // ist unsichtbar — gemessen 31.12.2026, role=row resolved aber "hidden";
    // Haus-Befund SCRUM-516/541: Header-Zellen haben Height 0).
    const dataRows = grid.locator('tr[data-row-key-value]:not([data-row-key-value="HEADER"])');
    await expect(dataRows.first(), 'Kontakt-List rendert keine Datenzeile').toBeVisible({ timeout: 30000 });
    const rowCount = await dataRows.count();
    expect(rowCount, `Datenzeilen in der Kontakt-List: ${rowCount}`).toBeGreaterThan(0);
  });
});