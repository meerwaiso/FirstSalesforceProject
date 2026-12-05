import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';

/**
 * [SCRUM-504] E2E: Handlungsbedarf-Liste „Kunden mit Handlungsbedarf"
 * (AC5 eigener Kundenstock, AC6 Sortierung, AC7 inaktiv raus, AC2-Grenze 90/91 im UI,
 * AC3-Zustand „nie kontaktiert" als —-Zeile, AC1-Datenspalten) + AC9-Render-Timing
 * mit einem Konto, das 500+ Aktivitäten hat (501 Events, Seed unten).
 *
 * NICHT hier: RecordPage-Widget-Fälle — die FlexiPage SCRUM504_LastContact ist deployt
 * aber NICHT aktiviert (gemessen 2026-12-05 per ariaSnapshot auf der lebenden Recordpage:
 * Karte „Letzter Kontakt" fehlt, Details-Tab vorhanden). Aktivierung = Setup-UI-Aktion
 * für User/DevOps (Haus 460; Architect-Übergabe-Hinweis (2), Kommentar 24294).
 *
 * Auth: frontdoor.jsp-Exchange in globalSetup/storageState (Haus-Regel, keine Login-Seite,
 * kein sid-Cookie). Kein networkidle (Lightning pollt). Locator: data-testid aus dem
 * LWC-Quelltext + Route per Probe verifiziert (2026-12-05: Liste rendert, Casing ok).
 *
 * Seed live gegen den Controller verifiziert (2026-12-05, READBACK-Lauf):
 * LIST status=OK count=317; Fixture-Reihenfolge NEVER(null) < D120(120) <
 * CHAN(100, E-Mail, „Tester Seed Name") < D95(95) < BIG-501(91, Termin, devops-agent) <
 * D91(91); D90/INACT/FOREIGN fehlen.
 */

const LIST_ROUTE = '/lightning/cmp/c__scr504AttentionList';
const NEVER = 'TEST-504-E2E-NEVER';
const D90 = 'TEST-504-E2E-D90';
const INACT = 'TEST-504-E2E-INACT';
const FOREIGN = 'TEST-504-E2E-FOREIGN';

/** sf apex run mit Fehler-Erkennung (Compile-Fehler können mit Exit 0 durchgehen). */
function sfApex(file: string): void {
  const out = execSync(`sf apex run --target-org Test-Org -f ${file}`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
    timeout: 240000,
    maxBuffer: 16 * 1024 * 1024,
  });
  if (/Error \(|EXECUTION_FAILED|Exception/.test(out)) {
    throw new Error(`Apex-Datei ${file} fehlgeschlagen:\n${out.slice(0, 800)}`);
  }
}

test.beforeAll(() => {
  sfApex('tests/e2e/scr504-seed.apex');
});

test.afterAll(() => {
  // Nicht schlucken: ein fehlgeschlagener Cleanup ist ein Fixture-Leck (Haus 497-Lektion).
  sfApex('tests/e2e/scr504-cleanup.apex');
});

/** Liste öffnen, Shell abwarten, Tabelle zurückgeben. */
async function openList(page: import('@playwright/test').Page) {
  await page.goto(LIST_ROUTE, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  const table = page.locator('[data-testid="scr504-list"]');
  await table.waitFor({ state: 'visible', timeout: 30000 });
  return table;
}

test('[AC5/AC6/AC7/AC2] Liste: eigene Kunden mit Handlungsbedarf, nie-kontaktierte zuerst, dann aufsteigend; 90-Tage-Grenze, inaktiv und fremd fehlen', async ({ page }) => {
  const table = await openList(page);

  // Karten-Titel (lightning-card) — beweist, dass die richtige Komponente lädt.
  await expect(page.getByText('Kunden mit Handlungsbedarf').first())
    .toBeVisible({ timeout: 15000 });

  // Ein Durchlauf über alle Zeilen (Stand des Seeds: ~317 Zeilen), dann filtern.
  const rows = await table.locator('tbody tr').evaluateAll((trs) =>
    trs.map((tr) => Array.from(tr.querySelectorAll('th, td'))
      .map((cell) => (cell.textContent || '').trim())));
  expect(rows.length, 'Tabelle hat Datenzeilen').toBeGreaterThan(0);

  const byName = new Map(rows.map((cells) => [cells[0], cells]));

  // AC6: nie-kontaktierte zuerst (als Block), dann Datum aufsteigend; Gleichstand Name auf.
  const fixtureOrder = rows.map((cells) => cells[0]).filter((n) => n.startsWith('TEST-504-E2E'));
  expect(fixtureOrder).toEqual([
    NEVER,                       // null-Datum → immer zuerst
    'TEST-504-E2E-D120',         // 120 Tage
    'TEST-504-E2E-CHAN',         // 100 Tage
    'TEST-504-E2E-D95',          // 95 Tage
    'TEST-504-E2E-BIG-501',      // 91 Tage (Gleichstand: BIG < D91 beim Namen)
    'TEST-504-E2E-D91',          // 91 Tage
  ]);

  // AC3 im Listen-Kontext: nie kontaktiert = —-Zeile (Datum UND Tage), nicht leer/Fehler.
  const neverRow = byName.get(NEVER);
  expect(neverRow, 'AC3: nie-kontaktiertes Konto ist in der Liste').toBeDefined();
  expect(neverRow![1], 'AC3: Datum — (nicht leer)').toBe('—');
  expect(neverRow![4], 'AC3: Tage — ').toBe('—');

  // AC1/Daten: Kanal-Label + „von" + Tage für geseedete Werte.
  const chan = byName.get('TEST-504-E2E-CHAN')!;
  expect(chan[2], 'AC1: Kanal-Label E-Mail').toBe('E-Mail');
  expect(chan[3], 'AC1: von = Snapshot-Name').toBe('Tester Seed Name');
  expect(chan[4], 'AC6: daysSince 100').toBe('100');
  const big = byName.get('TEST-504-E2E-BIG-501')!;
  expect(big[2], 'AC1: Kanal-Label Termin (Event-Winner)').toBe('Termin');
  expect(big[4], 'AC6: daysSince 91').toBe('91');

  // AC2-Grenze im UI: genau 90 Tage = KEIN Handlungsbedarf → fehlt.
  expect(byName.has(D90), 'AC2: genau 90 Tage nicht in der Liste').toBe(false);
  // AC7: inaktiv nie in der Liste.
  expect(byName.has(INACT), 'AC7: inaktives Konto nicht in der Liste').toBe(false);
  // AC5: fremder Account (OwnerId != Session-User) fehlt.
  expect(byName.has(FOREIGN), 'AC5: fremder Konto nicht in der Liste').toBe(false);

  // AC6: Tage-Spalte für alle datierten Fixtures aufsteigend (längstes Warten zuerst).
  const days = ['TEST-504-E2E-D120', 'TEST-504-E2E-CHAN', 'TEST-504-E2E-D95',
    'TEST-504-E2E-BIG-501', 'TEST-504-E2E-D91'].map((n) => Number(byName.get(n)![4]));
  expect(days).toEqual([120, 100, 95, 91, 91]);
});

test('[AC9] Liste mit 500+-Aktivitäten-Konto rendert unter 3 s (Schwellenwert: Architect-Vorschlag, PO-Bestätigung steht aus)', async ({ page }) => {
  await page.goto(LIST_ROUTE, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });

  // Render-Zeit: Shell steht → die letzte Fixture-Zeile (Position ~315/317) sichtbar.
  // Das misst Controller-Call + komplettes Tabellen-Render, nicht den Cold-Shell-Load.
  const t0 = Date.now();
  const bigRow = page.locator('[data-testid="scr504-row-account"]', { hasText: 'TEST-504-E2E-BIG-501' });
  await bigRow.waitFor({ state: 'visible', timeout: 30000 });
  const renderMs = Date.now() - t0;

  // Sanity: das 501-Activity-Konto ist wirklich in der gerenderten Liste.
  const listText = await page.locator('[data-testid="scr504-list"]').innerText();
  expect(listText, 'AC9: 500+-Aktivitäten-Konto in der Liste').toContain('TEST-504-E2E-BIG-501');

  test.info().annotations.push({ type: 'ac9-render-ms', description: String(renderMs) });
  expect(renderMs, `AC9: Listen-Render ${renderMs} ms < 3000 ms (Vorschlag — PO-Bestätigung ausstehend)`).toBeLessThan(3000);
});