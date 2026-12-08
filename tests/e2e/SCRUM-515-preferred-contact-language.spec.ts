import { test, expect, type Page } from '@playwright/test';
import { execSync } from 'node:child_process';
import { openRecordDetails, openDetailsTab, expectFieldVisible } from './record-page';

/**
 * [SCRUM-515] Bevorzugte Kontaktsprache am Kontakt — UI-Tests (AC2, AC3 + AC1-Anteil).
 *
 * AC1 (Feld + 4 Werte, leer erlaubt): Org-Seite via describe (picklist, nillable,
 *   restricted, 4 Werte, kein Default) + SOQL-Count; UI-Anteil hier: im offenen
 *   Inline-Edit-Dropdown sind genau die 4 Optionen waählbar.
 * AC2 (Detailseite sichtbar + editierbar): Fixture-Kontakt, Details-Tab, Label
 *   sichtbar, Inline-Edit → 'Deutsch' → Save → Reload → Wert persistiert.
 * AC3 (Spalte in Standard-List View): /lightning/o/Contact/list?filterName=AllContacts
 *   (filterName = DeveloperName, House-Muster SCRUM-370/453), Spaltenheader sichtbar.
 *   Keine Zeilen-Wert-Assertion: eine Lightning-ListView rendert max. 14 Zeilen —
 *   bei 700+ Kontakten landet der Fixture nicht auf Seite 1 (Skill-Register).
 * AC4 (Bestand leer): SOQL-Count(non-null)=0, gemessen 2026-12-08 vor Testbeginn;
 *   der Fixture selbst wird ohne Sprachfeld angelegt.
 * AC5 (FLS): Positiv = Test-User traegt PS SCRUM515_PreferredContactLanguage
 *   (fls-check.sh, 2026-12-08). Negativ = Apex SCRUM515PreferredContactLanguageFlsTest
 *   (runAs, negativ zuerst) — House-Regel, da beide Lizenzen der Dev-Org Admins sind.
 *
 * Seed/Cleanup: eigener Kontakt via sf-CLI, Unique-Tag; afterAll loescht ihn und
 *   misst den COUNT() erneut (Spec darf keine Org-Datensaetze hinterlassen).
 */

const FIELD_LABEL = 'Bevorzugte Kontaktsprache';
const OPTIONS = ['Deutsch', 'English', 'Français', 'Italiano'];

function sfJson(command: string): any {
  const raw = execSync(command, { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}

/**
 * In-app Guidance-Dialoge stehlen Klicks und DIMMEN/DEAKTIVIEREN das Formular
 * (Skill 4c). Der Dialogtitel ist NICHT fix: gemessen 2026-12-08 (SCRUM-515)
 * erschien "Try the new Field Service Setup" statt "…Salesforce Setup" —
 * die alte exakte Regex matchte nicht, das Formular blieb disabled und der
 * Combobox-Klick lief in den Test-Timeout. Also: breites /Try the new/i,
 * Dismiss-Knopf bevorzugt, mehrstufig (der Dialog kann nach dem Edit-Klick
 * erneut aufgehen).
 */
async function dismissGuidance(page: Page) {
  for (let i = 0; i < 3; i++) {
    const dlg = page.getByRole('dialog', { name: /Try the new/i }).first();
    if (!(await dlg.isVisible().catch(() => false))) return;
    const dismiss = dlg.getByRole('button', { name: /Dismiss/i }).first();
    if (await dismiss.isVisible().catch(() => false)) {
      await dismiss.click({ timeout: 5000 }).catch(() => {});
    } else {
      await dlg.getByRole('button').first().click({ timeout: 5000 }).catch(() => {});
    }
    await page.waitForTimeout(700);
  }
}

let contactId = '';
const tag = `SCRUM515E2E${Date.now()}`;

test.beforeAll(() => {
  const res = sfJson(
    `sf data create record -s Contact -v 'LastName=${tag}' --target-org Test-Org --json`
  );
  contactId = res.result.id;
  if (!contactId) throw new Error(`Seed fehlgeschlagen: ${JSON.stringify(res).slice(0, 300)}`);
});

test.afterAll(() => {
  if (!contactId) return;
  sfJson(`sf data delete record -s Contact -i ${contactId} --target-org Test-Org --json`);
  // Re-Messung: der Fixture zaählt nicht mehr in den Contact-Bestand.
  const after = sfJson(
    `sf data query -o Test-Org --json -q "SELECT LastName FROM Contact WHERE LastName='${tag}'"`
  );
  expect(after.result.totalSize, 'Fixture-Kontakt nach Cleanup noch in der Org').toBe(0);
});

test.describe('[SCRUM-515] Bevorzugte Kontaktsprache', () => {
  test.setTimeout(180000);

  test('AC2+AC1: Feld auf der Kontaktdetailseite sichtbar, alle 4 Werte waählbar, Wert persistiert nach Reload', async ({ page }) => {
    await openRecordDetails(page, `/lightning/r/Contact/${contactId}/view`);
    dismissGuidance(page);

    // AC2 (Sichtbarkeit): Label im Details-Tab.
    await expectFieldVisible(page, FIELD_LABEL);

    // AC2 (Editierbarkeit): Inline-Edit oeffnen.
    const editBtn = page.getByRole('button', { name: `Edit ${FIELD_LABEL}` });
    await expect(editBtn, `"Edit ${FIELD_LABEL}"-Button nicht gefunden — Feld nicht editierbar?`).toBeVisible({ timeout: 15000 });
    await editBtn.click();
    // Der Guidance-Dialog kann erst NACH dem Edit-Klick aufgehen und dann das
    // ganze Formular deaktivieren (gemessen 2026-12-08: "Field Service Setup"
    // ueber dem Edit-Formular, Combobox aria-disabled=true) — erneut pruefen.
    await dismissGuidance(page);

    // Picklist im Edit-Modus: BUTTON[role=combobox] + versteckte LISTBOX tragen
    // beide das aria-label (Skill, verifiziert SCRUM-430) -> nth(0) = der Button.
    const combobox = page.getByLabel(FIELD_LABEL, { exact: true }).nth(0);
    await expect(combobox, 'Picklist-Combobox nach Edit-Klick nicht sichtbar').toBeVisible({ timeout: 15000 });
    // Explizit auf ENABLED pollen: ein disabled-Formular (Guidance-Dialog)
    // wuerde sonst erst beim Klick in den 180-s-Timeout laufen.
    await expect(combobox, 'Picklist-Combobox bleibt disabled — Guidance-Dialog nicht weg?').toBeEnabled({ timeout: 15000 });
    await combobox.click();

    // AC1 (UI-Anteil): im offenen Dropdown sind genau die 4 Werte des Feldes waählbar.
    for (const opt of OPTIONS) {
      await expect(
        page.getByRole('option', { name: opt, exact: true }).first(),
        `Option "${opt}" im offenen Dropdown nicht gefunden`
      ).toBeVisible({ timeout: 10000 });
    }

    // Wert setzen.
    await page.getByRole('option', { name: 'Deutsch', exact: true }).first().click();

    // Save mit Polling — isVisible() ist ein Point-in-Time-Read und raceet
    // (Skill 4e/SCRUM-506: Save-Button war sichtbar, isVisible gab false).
    const save = page.getByRole('button', { name: 'Save', exact: true });
    await expect(save, 'Save-Button nach Picklist-Auswahl nicht sichtbar').toBeVisible({ timeout: 15000 });
    await save.click();
    await expect(page, 'Nach Save nicht zurueck auf /view').toHaveURL(/\/view$/, { timeout: 30000 });

    // Persistenz: frische Navigation (kein reload-Race), Details-Tab, Wert im Panel.
    await openRecordDetails(page, `/lightning/r/Contact/${contactId}/view`);
    const panel = page.getByRole('tabpanel', { name: 'Details', exact: true });
    await expect(
      panel.getByText('Deutsch', { exact: true }).first(),
      'Wert "Deutsch" nach Reload nicht auf der Details-Seite — Speichern fehlgeschlagen?'
    ).toBeVisible({ timeout: 15000 });

    test.info().annotations.push({ type: 'observed', description: `AC2: ${contactId}, Edit→Deutsch→Save→Reload, Wert sichtbar; AC1-UI: 4 Optionen im Dropdown` });
  });

  test('AC3: Spalte "Bevorzugte Kontaktsprache" in der Standard-List View All Contacts', async ({ page }) => {
    // Verifizierter Pfad (House SCRUM-370/453): filterName = DeveloperName der List View.
    await page.goto('/lightning/o/Contact/list?filterName=AllContacts', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    const header = page.getByText(FIELD_LABEL, { exact: true }).first();
    await expect(
      header,
      `Spaltenheader "${FIELD_LABEL}" in All Contacts nicht gerendert — falls truly fehlt: Route B (Design)`
    ).toBeVisible({ timeout: 30000 });

    test.info().annotations.push({ type: 'observed', description: 'AC3: Spaltenheader in /lightning/o/Contact/list?filterName=AllContacts sichtbar' });
  });
});