import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';

/**
 * [SCRUM-504] E2E: Handlungsbedarf-Liste „Kunden mit Handlungsbedarf"
 * (AC5 eigener Kundenstock, AC6 Sortierung + Tie-Break, AC7 inaktiv raus,
 *  AC2-Grenze 90/91 im UI, AC3-Zustand „nie kontaktiert" als —-Zeile, AC1-Datenspalten)
 * + AC9-Render-Timing der echten Liste.
 *
 * AC9-Aufteilung (Storage-Befund, siehe docs/SCRUM-504-notizen-tester.md):
 *  - Grenze „500+ Aktivitäten, <=6 SOQL <=1 DML je Recompute" beweist das Apex-Test
 *    SCRUM504LastContactTest (600 Aktivitäten, Limits-Delta) — frischer Own-Run im Comment.
 *  - Der E2E-Teil misst die Render-Zeit der PRODUKTIONS-Liste (~317 Zeilen). Das Rollup
 *    ist O(1) (Felder statt Live-Query, ADR-2) → die Render-Zeit ist aktivitätsmengen-
 *    unabhängig; ein 501-Event-Fixture wäre also decoration gewesen und sprengte bei
 *    Re-Seed den Org-Storage (Papierkorb-Doppelbelegung) → weggelassen.
 *
 * NICHT hier: RecordPage-Widget-Fälle — FlexiPage SCRUM504_LastContact deployt, aber
 * NICHT aktiviert (gemessen 2026-12-05 per ariaSnapshot: Karte „Letzter Kontakt" fehlt,
 * Details-Tab vorhanden). Aktivierung = Setup-UI-Aktion User/DevOps (Haus 460,
 * Architect-Übergabe 24294 Hinweis (2)). Die Liste läuft ohne Aktivierung.
 *
 * Auth: frontdoor.jsp globalSetup/storageState (Haus-Regel). Kein networkidle.
 * Locator: data-testid aus dem LWC-Quelltext; Route per Probe verifiziert (2026-12-05).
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
  if (/Error \(|EXECUTION_FAILED|System\.\w+Exception/.test(out)) {
    throw new Error(`Apex-Datei ${file} fehlgeschlagen:\n${out.slice(0, 800)}`);
  }
}

test.beforeAll(() => {
  sfApex('tests/e2e/scr504-seed.apex');   // idempotent: skip if fixtures exist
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

  // Ein Durchlauf über alle Zeilen, dann filtern (Liste rendert alle Zeilen, kein Pagination).
  const rows = await table.locator('tbody tr').evaluateAll((trs) =>
    trs.map((tr) => Array.from(tr.querySelectorAll('th, td'))
      .map((cell) => (cell.textContent || '').trim())));
  expect(rows.length, 'Tabelle hat Datenzeilen').toBeGreaterThan(0);

  const byName = new Map(rows.map((cells) => [cells[0], cells]));

  // AC6: nie-kontaktierte zuerst (als Block), dann Datum aufsteigend; Tie = Name auf.
  const fixtureOrder = rows.map((cells) => cells[0]).filter((n) => n.startsWith('TEST-504-E2E'));
  expect(fixtureOrder).toEqual([
    NEVER,                       // null-Datum → immer zuerst
    'TEST-504-E2E-D120',         // 120 Tage
    'TEST-504-E2E-CHAN',         // 100 Tage
    'TEST-504-E2E-D95',          // 95 Tage
    'TEST-504-E2E-D91A',         // 91 Tage (Tie, Name A < B)
    'TEST-504-E2E-D91B',         // 91 Tage (Tie, Name B)
  ]);

  // AC3 im Listen-Kontext: nie kontaktiert = —-Zeile (Datum UND Tage), nicht leer/Fehler.
  const neverRow = byName.get(NEVER);
  expect(neverRow, 'AC3: nie-kontaktiertes Konto ist in der Liste').toBeDefined();
  expect(neverRow![1], 'AC3: Datum — (nicht leer)').toBe('—');
  expect(neverRow![4], 'AC3: Tage —').toBe('—');

  // AC1/Daten: Kanal-Label + „von" + Tage für geseedete Werte.
  const chan = byName.get('TEST-504-E2E-CHAN')!;
  expect(chan[2], 'AC1: Kanal-Label E-Mail').toBe('E-Mail');
  expect(chan[3], 'AC1: von = Snapshot-Name').toBe('Tester Seed Name');
  expect(chan[4], 'AC6: daysSince 100').toBe('100');

  // AC2-Grenze im UI: genau 90 Tage = KEIN Handlungsbedarf → fehlt.
  expect(byName.has(D90), 'AC2: genau 90 Tage nicht in der Liste').toBe(false);
  // AC7: inaktiv nie in der Liste.
  expect(byName.has(INACT), 'AC7: inaktives Konto nicht in der Liste').toBe(false);
  // AC5: fremder Account (OwnerId != Session-User) fehlt.
  expect(byName.has(FOREIGN), 'AC5: fremdes Konto nicht in der Liste').toBe(false);

  // AC6: Tage-Spalte für alle datierten Fixtures aufsteigend (längstes Warten zuerst).
  const days = ['TEST-504-E2E-D120', 'TEST-504-E2E-CHAN', 'TEST-504-E2E-D95',
    'TEST-504-E2E-D91A', 'TEST-504-E2E-D91B'].map((n) => Number(byName.get(n)![4]));
  expect(days).toEqual([120, 100, 95, 91, 91]);
});

test('[AC9] Liste (~317 Zeilen, Produktionsstand) rendert unter 3 s — Grenze 500+ Aktivitäten via Apex-Test', async ({ page }) => {
  await page.goto(LIST_ROUTE, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });

  // Render-Zeit: Shell steht → Tabelle sichtbar. Das LWC rendert alle Zeilen in einem
  // Pass (for:each, kein Pagination) → Tabelle sichtbar = komplette Liste gerendert.
  const t0 = Date.now();
  const table = page.locator('[data-testid="scr504-list"]');
  await table.waitFor({ state: 'visible', timeout: 30000 });
  const renderMs = Date.now() - t0;

  // Sanity: die Liste ist vollständig (Produktionsstand ~317 Zeilen), nicht ein Bruchteil.
  const rowCount = await table.locator('tbody tr').count();
  expect(rowCount, 'AC9: vollständige Liste gerendert').toBeGreaterThan(300);

  test.info().annotations.push({ type: 'ac9-render-ms', description: String(renderMs) });
  test.info().annotations.push({ type: 'ac9-row-count', description: String(rowCount) });
  expect(renderMs, `AC9: Listen-Render ${renderMs} ms < 3000 ms (Architect-Vorschlag; PO-Bestätigung steht aus)`).toBeLessThan(3000);
});