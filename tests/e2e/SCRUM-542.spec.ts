/**
 * [SCRUM-542] "Anderen Kanal versuchen" — UI-Tests fuer AC1/2/3/4/5/8.
 *
 * Fixtures: tests/e2e/scr542-seed.apex (AAA-SCRUM-542-*, idempotent, vor
 * jedem Lauf neu gesetzt), Cleanup in afterAll (Leak-Sweep, Haus-497).
 * Apex-Abdeckung AC1/2/3/4/6/7 + AC8-FLS: SCRUM542MissedCallStreakTest +
 * SCRUM542MissedCallStreakFlsTest — Run 707WU00001bbQzjYAE, 62/62 Pass
 * (2026-12-19, Tester-eigener RunSpecifiedTests-Lauf).
 *
 * Geminierte Locators (Probe 2026-12-19, tests/e2e/_probe542.spec.ts):
 * - Details-Tab: "- text: Verpasste Anrufe in Folge <N>",
 *   "- text: Letzter verpasster Anrufversuch <DD.MM.YYYY|leer>",
 *   "- text: Anderen Kanal versuchen True|False".
 * - ListView: grid-name = Label "Wechsle den Kanal (542)"; Header-Zaehler
 *   "Select N item(s)"; Zeile per Record-Link (Haus-541-Grid-Muster).
 */
import { execSync } from 'child_process';
import path from 'path';
import { test, expect } from '@playwright/test';
import { openRecordDetails } from './record-page';

const ORG = 'Test-Org';
const FIX = {
  one: 'AAA-SCRUM-542-ONE',
  marked: 'AAA-SCRUM-542-MARKED',
  resetCall: 'AAA-SCRUM-542-RESETCALL',
  resetMail: 'AAA-SCRUM-542-RESETMAIL',
  clean: 'AAA-SCRUM-542-CLEAN',
};
const MARKED_LABEL = 'Wechsle den Kanal (542)';

/** SOQL mit Warnungs-Scherbung (sf schreibt Update-Warning vor das JSON). */
function soql(query: string): any {
  const out = execSync(
    `sf data query --query "${query.replace(/"/g, '\\"')}" --target-org ${ORG} --json 2>/dev/null || true`,
    { env: { ...process.env, FORCE_COLOR: '0' }, encoding: 'utf-8' },
  );
  return JSON.parse(out.slice(out.indexOf('{'))).result;
}

function apexFile(rel: string): void {
  execSync(`sf apex run -f ${rel} --target-org ${ORG}`, {
    env: { ...process.env, FORCE_COLOR: '0' },
    encoding: 'utf-8',
    timeout: 240000,
  });
}

function contactId(lastName: string): string {
  const recs = soql(`SELECT Id FROM Contact WHERE LastName='${lastName}'`).records;
  expect(recs.length, `Fixture ${lastName} fehlt — Seed defekt`).toBe(1);
  return recs[0].Id;
}

/** Heute als DD.MM.YYYY (Org-Locale, gemessen — NICHT ISO). */
function todayDDMMYYYY(): string {
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, '0');
  return `${p(d.getDate())}.${p(d.getMonth() + 1)}.${d.getFullYear()}`;
}

test.describe('[SCRUM-542] Missed-Call-Streak (UI)', () => {
  test.describe.configure({ timeout: 240000 });

  const ids: Record<keyof typeof FIX, string> = {} as Record<keyof typeof FIX, string>;
  let markedOrgCount = 0;

  test.beforeAll(() => {
    apexFile(path.resolve('tests/e2e/scr542-seed.apex'));
    for (const key of Object.keys(FIX) as Array<keyof typeof FIX>) ids[key] = contactId(FIX[key]);
    // AC5-Referenz: org-weit markierte Kontakte (Scope Everything).
    markedOrgCount = soql(`SELECT COUNT() FROM Contact WHERE Try_Another_Channel__c = true`).totalSize;
    console.log(`[AC5] org-weit markiert (SOQL): ${markedOrgCount}`);
  });

  test.afterAll(() => {
    try {
      apexFile(path.resolve('tests/e2e/scr542-cleanup.apex'));
    } catch {
      /* best effort */
    }
    const left = soql(`SELECT COUNT() FROM Contact WHERE LastName LIKE 'AAA-SCRUM-542-%'`).totalSize;
    console.log(`[CLEANUP] verbleibende AAA-SCRUM-542-*: ${left}`);
    expect(left, 'Fixture-Leak: AAA-SCRUM-542-* muss weg sein').toBe(0);
  });

  test('AC2: ab dem dritten verpassten Anruf sind Marker, Zahl und Datum sichtbar', async ({ page }) => {
    await openRecordDetails(page, `/lightning/r/Contact/${ids.marked}/view`);
    const snap = await page.ariaSnapshot();
    // Probe-Format: "- text: <Label> <Wert>" (Value direkt am Label-Text).
    expect(snap, 'Streak-Zahl 3 fehlt auf dem Details-Tab').toMatch(/text: Verpasste Anrufe in Folge 3\b/);
    expect(snap, 'Datum des letzten Versuchs fehlt').toMatch(
      new RegExp(`text: Letzter verpasster Anrufversuch ${todayDDMMYYYY().replace(/\./g, '\\.')}\\b`),
    );
    expect(snap, 'Marker "Anderen Kanal versuchen" ist nicht gesetzt').toMatch(/text: Anderen Kanal versuchen True\b/);
  });

  test('AC8: die drei Felder liegen auf dem Kontakt-Layout (Sichtbarkeit)', async ({ page }) => {
    // Edit-Lock (editable=false) ist Plattform-Force: FlsTest
    // fields_invisibleWithoutPS_readOnlyWithPS_triggerWriteSucceeds (Pass).
    // Ein UI-Edit-Versuch in dieser Admin-Session würde die Rep-FLS nicht
    // abbilden ( Profil-Recht ueberschreibt PS) — deshalb hier nur Sichtbarkeit.
    await openRecordDetails(page, `/lightning/r/Contact/${ids.marked}/view`);
    const snap = await page.ariaSnapshot();
    expect(snap, 'Feld "Verpasste Anrufe in Folge" fehlt auf dem Layout').toContain('Verpasste Anrufe in Folge');
    expect(snap, 'Feld "Letzter verpasster Anrufversuch" fehlt auf dem Layout').toContain('Letzter verpasster Anrufversuch');
    expect(snap, 'Feld "Anderen Kanal versuchen" fehlt auf dem Layout').toContain('Anderen Kanal versuchen');
  });

  test('AC1: ein verpasster Anruf zeigt Streak 1', async ({ page }) => {
    await openRecordDetails(page, `/lightning/r/Contact/${ids.one}/view`);
    const snap = await page.ariaSnapshot();
    expect(snap, 'Streak nach einem verpassten Anruf ist nicht 1').toMatch(/text: Verpasste Anrufe in Folge 1\b/);
    expect(snap, 'Marker darf nach einem einzigen Anruf nicht gesetzt sein').toMatch(/text: Anderen Kanal versuchen False\b/);
  });

  test('AC3: erreichter Anruf setzt zurueck (Streak 0, Datum leer, Marker weg)', async ({ page }) => {
    await openRecordDetails(page, `/lightning/r/Contact/${ids.resetCall}/view`);
    const snap = await page.ariaSnapshot();
    expect(snap, 'Streak ist nacherreichtem Anruf nicht 0').toMatch(/text: Verpasste Anrufe in Folge 0\b/);
    expect(snap, 'Datum sollte nach Reset leer sein').toMatch(/text: Letzter verpasster Anrufversuch\s*$/m);
    expect(snap, 'Marker ist nach Reset nicht weg').toMatch(/text: Anderen Kanal versuchen False\b/);
  });

  test('AC4: ein anderer Aufnahmeweg (completed E-Mail-Task) setzt zurueck', async ({ page }) => {
    await openRecordDetails(page, `/lightning/r/Contact/${ids.resetMail}/view`);
    const snap = await page.ariaSnapshot();
    expect(snap, 'Streak ist nach E-Mail-Kontakt nicht 0').toMatch(/text: Verpasste Anrufe in Folge 0\b/);
    expect(snap, 'Datum sollte nach Reset leer sein').toMatch(/text: Letzter verpasster Anrufversuch\s*$/m);
    expect(snap, 'Marker ist nach Reset nicht weg').toMatch(/text: Anderen Kanal versuchen False\b/);
  });

  test('AC5: ListView zeigt genau die markierten Kontakte', async ({ page }) => {
    await page.goto('/lightning/o/Contact/list?filterName=Try_Another_Channel', {
      waitUntil: 'domcontentloaded',
      timeout: 60000,
    });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(6000);

    const grid = page.getByRole('grid', { name: MARKED_LABEL });
    await expect(grid, 'ListView-Grid mit Label fehlt').toHaveCount(1);

    // Header-Zaehler == Org-Zaehlung (List Views rendern max. 14 Zeilen —
    // der Zaehler ist die belastbare Groesse, Haus-541/516).
    const stated = Number(
      (await grid.getByRole('row').nth(0).ariaSnapshot())
        .replace(/\s+/g, ' ')
        .match(/Select (\d+) items?/)?.[1] ?? '0',
    );
    expect(stated, 'AC5: Listengroesse != org-weit markierte Kontakte').toBe(markedOrgCount);

    // Markierter Fixture ist gelistet (AAA-Sortierung -> Seite 1).
    const markedRow = grid
      .getByRole('row')
      .filter({ has: page.getByRole('link', { name: FIX.marked, exact: true }) });
    await expect(markedRow, 'markierter Fixture fehlt in der ListView').toHaveCount(1);

    // Nicht markiertere Fixtures duerfen nicht gelistet sein.
    const body = await page.evaluate(() => document.body.innerText);
    expect(body, `${FIX.clean} ist nicht markiert und darf nicht in der Liste stehen`).not.toContain(FIX.clean);
    expect(body, `${FIX.resetCall} ist nicht markiert und darf nicht in der Liste stehen`).not.toContain(FIX.resetCall);
  });
});