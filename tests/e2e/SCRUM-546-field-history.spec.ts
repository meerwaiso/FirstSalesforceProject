import { test, expect } from '@playwright/test';
import { execSync } from 'node:child_process';
import path from 'node:path';

/**
 * [SCRUM-546] Field-History-Liste im Account-Layout — UI-Test (AC6-Retest).
 *
 * Defekt-Hintergrund (SCRUM-545 AC6): FHT war aktiviert, aber es gab KEINE
 * UI-Oberfläche für Finance. Fix: RelatedEntityHistoryList-Block im Account-Layout
 * (PR #292, Token aus Org-Retrieval). Org hat den Eintrag seit dem User-Step —
 * dieser Test prüft die gerenderte Liste gegen den Org-Zustand.
 *
 * Abgedeckt hier: Design-Test-Plan T1 (E2E). T2 (AccountHistory-SOQL-Readback)
 * und T3 (Repo/Drift + PR-CI) sind CLI-Artefakte und stehen im Tester-Notizen-
 * Dokument — laut Architect-Handoff 24863 sind E2E + CLI-Readback die
 * Beweis-Artefakte; Apex-Asserts gegen FHT im Test-Kontext sind unverifiziert
 * und werden hier NICHT verlangt.
 *
 * DOM-Formen (geprobt 2026-12-20, scratch/probe546-hist{,2,3}.js — nicht geraten):
 *   - Heading im Related-Tab: „Account History (3)“ (Zähler-Suffix — NICHT exakt
 *     matchen, regex /Account History/ verwenden).
 *   - Zeilen (role=row) als Text: „20.12.2026, 13:28 Kreditlimit devops-agent
 *     50.000 €“ bzw. „… 50.000 € 75.000 €“ — Feld appears als LABEL („Kreditlimit“),
 *     nicht als API-Name; Currency-Werte mit Tausenderpunkt + „ €“.
 *   -VIRTUALIZATION-TRAP: im Default-Viewport rendert der Heading, aber die Zeilen
 *     nicht; scrollIntoView montiert die Liste sogar weg. Lösung: Viewport
 *     1280×2400 (test.use) und NICHT scrollen.
 *   - Record-Page: Header-Selector div.slds-global-header/one-appnav, dann ~9 s
 *     warten (Haus: Controls malen ~6 s nach dem Header); Related-Tab via
 *     getByRole('tab', { name: 'Related' }) + 5 s.
 *
 * Seed/Cleanup: tests/e2e/scr546-e2e-{seed,clean}.apex via sf apex run --file.
 * Der Seed sweeppt AAA-SCRUM546% vor dem Insert (re-run-fähig, Haus 497).
 */

const NAME_HIST = 'AAA-SCRUM546-E2E-HIST';
const APEX_SEED = path.resolve(__dirname, 'scr546-e2e-seed.apex');
const APEX_CLEAN = path.resolve(__dirname, 'scr546-e2e-clean.apex');

function sfApex(file: string): string {
  return execSync(`sf apex run --target-org Test-Org --file ${file}`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
}

test.use({ viewport: { width: 1280, height: 2400 } });

let accountUrl = '';

test.beforeAll(() => {
  const out = sfApex(APEX_SEED);
  const m = out.match(/SCR546-E2E-SEEDED\s+(\w+)/);
  expect(m, 'Seed lieferte keine Account-Id: ' + out.slice(-300)).toBeTruthy();
  const base = JSON.parse(
    execSync('sf org display --target-org Test-Org --json', { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] })
      .replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')
  ).result.instanceUrl.replace('.my.salesforce.com', '.lightning.force.com');
  accountUrl = `${base}/lightning/r/${m![1]}/view`;
});

test.afterAll(() => {
  sfApex(APEX_CLEAN);
});

test('[SCRUM-546] T1: Field-History-Liste rendert die Kreditlimit-Änderungen mit wer/wann/alt/neu', async ({ page }) => {
  await page.goto(accountUrl, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.waitForTimeout(9000);
  const rel = page.getByRole('tab', { name: 'Related' });
  await rel.click();
  await page.waitForTimeout(5000);

  // (a) Die Liste existiert und ist sichtbar — vor dem Fix gar nicht vorhanden.
  const heading = page.getByRole('heading', { name: /Account History/ });
  await expect(heading.first(), 'Field-History-Liste im Related-Tab fehlt').toBeVisible({ timeout: 20000 });

  // (b) Zwei Änderungszeilen mit Feld-Label, Wer, Alt- und Neu-Wert.
  const rows = page.getByRole('row');
  await expect(
    rows.filter({ hasText: 'Kreditlimit' }).filter({ hasText: '75.000' }),
    'Zeile mit Kreditlimit-Änderung auf 75.000 fehlt'
  ).not.toHaveCount(0, { timeout: 20000 });
  await expect(
    rows.filter({ hasText: '50.000' }).filter({ hasText: '75.000' }),
    'Alt/Neu-Paar 50.000 -> 75.000 fehlt'
  ).not.toHaveCount(0);

  // (c) Wer hat geändert: der CLI-User (Finance-PS-Kontext) steht in der Zeile.
  await expect(
    rows.filter({ hasText: 'Kreditlimit' }).filter({ hasText: 'devops-agent' }),
    'Änderungszeile ohne Benutzer devops-agent'
  ).not.toHaveCount(0);

  // (d) Wann: Datumszeile im Format TT.MM.JJJJ, HH:MM der Seed-Zeit (heute).
  const today = new Date();
  const dd = String(today.getDate()).padStart(2, '0');
  const mm = String(today.getMonth() + 1).padStart(2, '0');
  await expect(
    rows.filter({ hasText: `${dd}.${mm}.` }).filter({ hasText: 'Kreditlimit' }),
    `Keine Änderungszeile mit Datum ${dd}.${mm}.`
  ).not.toHaveCount(0);
});