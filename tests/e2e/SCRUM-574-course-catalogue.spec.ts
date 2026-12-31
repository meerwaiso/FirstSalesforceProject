import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';
import { requireData } from './preflight';
import { openRecordPage } from './record-page';

/**
 * [SCRUM-574] Tester-E2E: UI-Nachweis fuer AC1/AC2 (Architect-Prueffrahmen
 * Jira 25204). Funktionale Abdeckung (AC3/AC4/AC5, Guards, Bulk, FLS) liegt in
 * der Apex-Suite (SCRUM574_CourseCatalogueTest 12/12 + SCRUM574_TesterAccessTest
 * 2/2, beide vom Tester selbst gelaufen, Run 707WU00001dzjv2 / Deploy 31.12.).
 *
 * DOM-Befund 31.12. (ariaSnapshot, Viewport 1280x2400 — Skill 546):
 * - Record-Pages dieser Objekte oeffnen AUF DEM DETAILS-TAB (anders als
 *   Contact; tab "Details" [selected] gemessen) — openDetailsTab nicht noetig.
 * - Feldzeilen sind listitems im tabpanel "Details": "Price 500,00 €",
 *   "Qualification validity (months) 12" usw.
 * - Related Lists liegen auf dem TAB "Related": Headings "Course dates (1)",
 *   "Course trainers (1)", "Course device models (1)" (Prefix-Regex, Skill 4b2),
 *   Zeilen als gridcell/rowheader mit Link auf den record.
 * - Labels aus force-app/.../fields/*.field-meta.xml (gemessen): Trainer,
 *   Minimum participants, Location type, Capacity, Date, Price.
 *
 * AC2-Status beim ersten Lauf (31.12.): DER ROT BEI ORG-LAYOUT-DRIFT —
 * das Org-Layout "Course Date Layout" enthaelt Trainer__c und
 * Min_Participants__c NICHT (retrieve+diff gemessen), obwohl die Branch-
 * Version sie hat; FLS ausgeschlossen (SOQL als CLI-User liefert beide Felder).
 * Defekt-Bug-Ticket folgt; der Spec-Assert bleibt am AC orientiert und wird
 * gruen, sobald das Layout aus dem Branch in der Test-Org deployt ist.
 */

/** House-Pattern (tests/e2e/org.ts): Daten per sf CLI resolve-n, nie Ids hardcoden. */
function sfQuery(soql: string): any[] {
  const raw = execSync(`sf data query --query ${JSON.stringify(soql)} --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  const data = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
  return data?.result?.records ?? [];
}

const COURSE_TITLE = 'TEST-SCRUM574 Robotik Basics';

let courseId: string;
let dateId: string;
let trainerName: string;
let productName: string;
let dateDisplay: string[];

/** Datums-Render folgt der Browser-Locale (Skill: M/D/YYYY vs DD.MM.YYYY). */
function dateVariants(iso: string): string[] {
  const d = new Date(iso);
  const dd = String(d.getUTCDate()).padStart(2, '0');
  const mm = String(d.getUTCMonth() + 1).padStart(2, '0');
  const yyyy = d.getUTCFullYear();
  return [
    `${mm}/${d.getUTCDate()}/${yyyy}`,
    `${d.getUTCMonth() + 1}/${d.getUTCDate()}/${yyyy}`,
    `${dd}.${mm}.${yyyy}`,
    iso,
  ];
}

test.describe('SCRUM-574 Course catalogue (Tester-E2E)', () => {
  test.beforeAll(() => {
    // Seed laeuft separat: sf apex run --file tests/e2e/scr574-e2e-seed.apex -o Test-Org
    // Title__c ist ein Textfeld und ggf. nicht SOQL-filterbar -> Select + Match in Memory (Haus 564).
    const courses = sfQuery('SELECT Id, Title__c FROM Course__c');
    const c = courses.find((r: any) => r.Title__c === COURSE_TITLE);
    if (!c) throw new Error(`Course-Fixture '${COURSE_TITLE}' fehlt — Seed ausfuehren.`);
    courseId = c.Id;

    requireData([
      { ac: 'AC1', what: 'Course-Fixture', soql: `SELECT Id FROM Course__c WHERE Id = '${courseId}'` },
      { ac: 'AC1', what: 'freigegebener Trainer (Junction)', soql: `SELECT Id FROM Course_Trainer__c WHERE Course__c = '${courseId}'`, min: 1 },
      { ac: 'AC1', what: 'Geraetemodell (Junction)', soql: `SELECT Id FROM Course_Device_Model__c WHERE Course__c = '${courseId}'`, min: 1 },
      { ac: 'AC2', what: 'Termin-Fixture', soql: `SELECT Id FROM Course_Date__c WHERE Course__c = '${courseId}'`, min: 1 },
    ]);

    const d = sfQuery(`SELECT Id, Date__c FROM Course_Date__c WHERE Course__c = '${courseId}'`)[0];
    dateId = d.Id;
    dateDisplay = dateVariants(d.Date__c);
    // sf --json liefert Relationship-Felder NESTED ({Product__r:{Name}}) —
    // flacher Key 'Product__r.Name' ist undefined (gemessen: TypeError Run 13:21).
    const tr = sfQuery(`SELECT Trainer__r.Name FROM Course_Trainer__c WHERE Course__c = '${courseId}'`)[0];
    trainerName = tr['Trainer__r.Name'] ?? tr.Trainer__r?.Name;
    const pm = sfQuery(`SELECT Product__r.Name FROM Course_Device_Model__c WHERE Course__c = '${courseId}'`)[0];
    productName = pm['Product__r.Name'] ?? pm.Product__r?.Name;
    if (!trainerName || !productName) {
      throw new Error(`Fixture-Namen nicht resolve-n: trainer=${trainerName} product=${productName}`);
    }
  });

  test.use({ viewport: { width: 1280, height: 2400 } }); // Skill 546: Related-Listen rendern nur hoehe

  test('[AC1] Kurs zeigt Preis, Gueltigkeit, Geraetemodelle und Trainer', async ({ page }) => {
    test.setTimeout(180000);
    await openRecordPage(page, `/lightning/r/Course__c/${courseId}/view`);

    // --- Details-Tab (oeffnet von selbst, gemessen): Feldzeilen als listitems ---
    const details = page.getByRole('tabpanel', { name: 'Details' });
    await expect(details, 'Details-Tabpanel nicht gerendert').toBeVisible({ timeout: 30000 });
    // hasText matcht gegen textContent: zwischen benachbarten Elements gibt es
    // dort KEIN Leerzeichen ('Price500,00 €') — verankerte Regexe mit \b
    // deshalb gemessen falsche 0 Treffer (Run 13:19), unverankert korrekt.
    const price = details.getByRole('listitem').filter({ hasText: /Price/ });
    await expect(price, 'Feld Price fehlt auf dem Kurs-Layout').toHaveCount(1);
    await expect(price.first(), 'Price-Wert 500 fehlt').toContainText(/500/);
    const validity = details.getByRole('listitem').filter({ hasText: /Qualification validity \(months\)/ });
    await expect(validity, 'Feld Qualification validity (months) fehlt').toHaveCount(1);
    await expect(validity.first()).toContainText(/12/);
    await expect(
      details.getByRole('listitem').filter({ hasText: /Qualification never expires/ }),
      'Feld Qualification never expires fehlt'
    ).toHaveCount(1);

    // --- Related-Tab: Geraetemodelle + freigegebene Trainer ---
    const related = page.getByRole('tab', { name: 'Related' });
    await related.click();
    await page.waitForTimeout(4000); // Controls malen nach dem Tab-Wechsel (gemessen)
    const snap = await page.locator('body').ariaSnapshot();
    // Headings tragen den Count (Skill 4b2: Prefix-Regex, Zeile endet mit ":")
    expect(snap).toMatch(/heading "Course device models \(\d+\)"/);
    expect(snap).toMatch(/heading "Course trainers \(\d+\)"/);
    expect(snap, `Device-Model-Zeile '${productName}' fehlt`).toContain(productName);
    expect(snap, `Trainer-Zeile '${trainerName}' fehlt`).toContain(trainerName);
  });

  test('[AC2] Termin zeigt Ortstyp, Trainer, Kapazitaet, Mindestteilnehmer', async ({ page }) => {
    test.setTimeout(180000);
    await openRecordPage(page, `/lightning/r/Course_Date__c/${dateId}/view`);

    const details = page.getByRole('tabpanel', { name: 'Details' });
    await expect(details, 'Details-Tabpanel nicht gerendert').toBeVisible({ timeout: 30000 });
    const item = (re: RegExp) => details.getByRole('listitem').filter({ hasText: re });

    await expect(item(/Location type/), 'Feld Location type fehlt').toHaveCount(1);
    await expect(item(/Location type/).first(), 'Ortstyp-Wert fehlt').toContainText(/Our premises|Customer site|Unternehmen|Kundenseite/i);
    await expect(item(/Capacity/), 'Feld Capacity fehlt').toHaveCount(1);
    await expect(item(/Capacity/).first(), 'Kapazitaet 10 fehlt').toContainText(/10/);
    // ^-anchored Regexe matchen NICHT: textContent enthaelt vor dem sichtbaren
    // Label vermutlich verborgenen Text (gemessen: /^Date\b/ -> 0 Treffer,
    // /Date/ -> 1). Unverankert ueberall, wo das Label eindeutig ist.
    await expect(item(/Date/), 'Feld Date fehlt').toHaveCount(1);
    const dateLine = await item(/Date/).first().innerText();
    expect(
      dateDisplay.some((v) => dateLine.includes(v)),
      `Termindatum fehlt (Zeile: '${dateLine}', erwartet eine Variante von ${dateDisplay.join(' | ')})`
    ).toBe(true);
    // AC2 verlangt Trainer + Mindestteilnehmerzahl auf dem Termin:
    await expect(item(/Trainer/), 'Feld Trainer fehlt auf dem Termin-Layout').toHaveCount(1);
    await expect(item(/Trainer/).first(), `Trainer-Wert '${trainerName}' fehlt`).toContainText(trainerName);
    await expect(item(/Minimum participants/), 'Feld Minimum participants fehlt').toHaveCount(1);
    await expect(item(/Minimum participants/).first(), 'Mindestteilnehmer 3 fehlt').toContainText(/3/);
  });
});