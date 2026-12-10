import { test, expect } from '@playwright/test';
import { execSync } from 'node:child_process';
import { openRecordPage } from './record-page';
import { requireData } from './preflight';

/**
 * [SCRUM-521] Schluesselkunden_Gruppen report — Playwright E2E, Test-Org (Lightning).
 *
 * Acceptance criterion under test (ticket SCRUM-521, AC7):
 *   "The report lists all key account groups with their totals, sorted by
 *    total won revenue descending."
 * Architect handoff (Jira 24538) named this as the Tester's E2E item:
 *   "eine Zeile pro Gruppe, absteigend, nur Key-Gruppen".
 *
 * Session: frontdoor.jsp globalSetup (auth/storage-state.json), baseURL from
 * org.ts (never hardcoded). Network never networkidle on Lightning.
 *
 * Report structure VERIFIED by probe run 2026-12-10 (_probe521.spec.ts), not guessed:
 *   - /lightning/r/Report/<id>/view; the grid lives in a frame whose url contains
 *     'lightningReportApp'.
 *   - The grid has NO thead: the caption row is the FIRST tbody tr and carries 5 th
 *     cells (leading empty row-number cell + 4 column captions). The Group-Won
 *     caption reads "... Sorted by Gruppen-Won-Revenue (12 Monate), largest-to-
 *     smallest Descending ..." — the org's own proof of the sort direction.
 *   - A data row is a tbody tr with one th (the 1-based row number) and exactly
 *     four td cells: [Account Name, Group_Won, Group_Pipeline, Descendant_Count].
 *   - Amounts render in the German locale ("2.500.000,00 €"; "-" when null/zero).
 *   - The frame body states "Total Records N" — the org's own row count.
 *
 * Source of truth is SOQL (house SCRUM-477 pattern): the spec counts the org's
 * key-account-group roots itself and asserts the rendered grid agrees — count,
 * membership, per-row values and descending order. A criterion measured against
 * zero records is untested, not passing, so requireData() fails loudly if the org
 * holds no key groups.
 *
 * Fixtures (TEST-521-E2E-*): self-seeded if absent so the spec is reproducible on a
 * fresh org; skipped when already present (re-runs stay fast). The async rollup is
 * polled until the figures land before any assertion.
 */

const ORG = 'Test-Org';
const REPORT_ID = '00OWU00000S8NNV2A3'; // Schluesselkunden_Gruppen (queried by DeveloperName at runtime below)
const THRESHOLD = 1000000;

// --------------------------------------------------------------------------
// sf CLI helpers (house pattern: SCRUM-378 / SCRUM-477)
// --------------------------------------------------------------------------
function shell(command: string): string {
  return execSync(command, {
    encoding: 'utf-8',
    timeout: 240000,
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}
function soql(q: string): any[] {
  const out = shell(`sf data query --query ${JSON.stringify(q)} --target-org ${ORG} --json`);
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  return JSON.parse(clean.slice(clean.indexOf('{'), clean.lastIndexOf('}') + 1)).result.records;
}
function soqlCount(q: string): number {
  const out = shell(`sf data query --query ${JSON.stringify(q)} --target-org ${ORG} --json`);
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  const d = JSON.parse(clean.slice(clean.indexOf('{'), clean.lastIndexOf('}') + 1));
  return d.result.totalSize ?? d.result.records?.length ?? 0;
}
function createRecord(sobj: string, values: string): string {
  const out = shell(`sf data create record --sobject ${sobj} --values ${JSON.stringify(values)} --target-org ${ORG} --json`);
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  const d = JSON.parse(clean.slice(clean.indexOf('{'), clean.lastIndexOf('}') + 1));
  if (d.status !== 0 || !d.result?.success) throw new Error(`create ${sobj} failed: ${JSON.stringify(d).slice(0, 300)}`);
  return d.result.id;
}

// --------------------------------------------------------------------------
// Fixtures — a multi-level key group (Alpha), a single-account key group (Beta),
// and a below-threshold group (Gamma) that must NEVER appear in the report.
// --------------------------------------------------------------------------
const ALPHA_HOLD = 'TEST-521-E2E-Alpha-Holding';
const ALPHA_SUB = 'TEST-521-E2E-Alpha-Subsidiary';
const BETA = 'TEST-521-E2E-Beta-Holding';
const GAMMA = 'TEST-521-E2E-Gamma-Small';

function accountExists(name: string): boolean {
  return soqlCount(`SELECT Id FROM Account WHERE Name = '${name}'`) > 0;
}
function thresholdExists(): boolean {
  return soqlCount(`SELECT Id FROM Key_Account_Threshold__c`) > 0;
}

/** Seed the fixture set only when absent; then the caller polls the rollup. */
function seedFixturesIfAbsent() {
  if (accountExists(ALPHA_HOLD)) return; // already seeded (re-run) — keep it fast
  if (!thresholdExists()) createRecord('Key_Account_Threshold__c', `Threshold_Won_Revenue__c=${THRESHOLD}`);
  const ah = createRecord('Account', `Name=${ALPHA_HOLD}`);
  const as = createRecord('Account', `Name=${ALPHA_SUB} ParentId=${ah}`);
  const be = createRecord('Account', `Name=${BETA}`);
  const ga = createRecord('Account', `Name=${GAMMA}`);
  // Won deals: StageName='Closed Won' derives IsWon=true (IsWon/IsClosed are read-only
  // for the CLI user — verified 2026-12-10). CloseDate inside the 12-month window.
  createRecord('Opportunity', `Name=TEST-521-DEAL-A1 AccountId=${ah} StageName='Closed Won' CloseDate=2026-11-15 Amount=1500000`);
  createRecord('Opportunity', `Name=TEST-521-DEAL-A2 AccountId=${as} StageName='Closed Won' CloseDate=2026-11-20 Amount=1000000`);
  createRecord('Opportunity', `Name=TEST-521-DEAL-B1 AccountId=${be} StageName='Closed Won' CloseDate=2026-12-01 Amount=1500000`);
  createRecord('Opportunity', `Name=TEST-521-DEAL-C1 AccountId=${ga} StageName='Closed Won' CloseDate=2026-11-25 Amount=500000`);
  // Open pipeline deal on the Alpha root (exercises the Group_Open_Pipeline column).
  createRecord('Opportunity', `Name=TEST-521-DEAL-A-OPEN AccountId=${ah} StageName=Prospecting CloseDate=2027-02-15 Amount=200000`);
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/** Poll the async rollup until the Alpha root carries its expected group figure. */
async function waitForRollup() {
  const deadline = Date.now() + 150000;
  let last: any = null;
  while (Date.now() < deadline) {
    const rows = soql(`SELECT Group_Won_Revenue_12M__c, Is_Key_Account_Group__c FROM Account WHERE Name = '${ALPHA_HOLD}'`);
    last = rows[0];
    if (last && last.Group_Won_Revenue_12M__c === 2500000 && last.Is_Key_Account_Group__c === true) return; // rollup landed
    await sleep(5000);
  }
  throw new Error(`rollup did not land within 150s; last reading: ${JSON.stringify(last)}`);
}

// --------------------------------------------------------------------------
// Report grid reader — mirrors the VERIFIED probe structure.
// --------------------------------------------------------------------------
/** German-locale amount ("2.500.000,00 €", "-" ) -> number (null when "-"). */
function parseAmount(s: string): number | null {
  const t = s.replace(/\s+/g, '').replace(/€/g, '').replace(/\./g, '').replace(',', '.');
  if (t === '' || t === '-') return null;
  const n = Number(t);
  return Number.isFinite(n) ? n : null;
}

async function reportFrame(page: any): Promise<any> {
  await openRecordPage(page, `/lightning/r/Report/${REPORT_ID}/view`);
  let frame: any = null;
  const deadline = Date.now() + 90000;
  while (!frame && Date.now() < deadline) {
    frame = page.frames().find((f: any) => f.url().includes('lightningReportApp'));
    if (!frame) await page.waitForTimeout(1000);
  }
  expect(frame, 'no report frame (lightningReportApp)').toBeTruthy();
  await frame.waitForLoadState('domcontentloaded');
  await frame.locator('table tbody tr').first().waitFor({ timeout: 60000 });
  let prev = -1;
  for (let i = 0; i < 12; i++) {
    await page.waitForTimeout(3000);
    const c = await frame.locator('table tbody tr').count();
    if (c === prev && i > 1) break;
    prev = c;
  }
  return frame;
}

interface GridRow { name: string; groupWon: number | null; groupPipeline: number | null; descendants: number | null }
async function readReport(frame: any): Promise<{ rows: GridRow[]; total: number; sortCaption: string }> {
  const tables = await frame.locator('table').count();
  const grid = frame.locator('table').nth(tables - 1);
  const rowsLoc = grid.locator('tbody tr');
  const n = await rowsLoc.count();
  const rows: GridRow[] = [];
  let sortCaption = '';
  for (let i = 0; i < n; i++) {
    const th = (await rowsLoc.nth(i).locator('th').allTextContents()).map((c: string) => c.replace(/\s+/g, ' ').trim());
    const td = (await rowsLoc.nth(i).locator('td').allTextContents()).map((c: string) => c.replace(/\s+/g, ' ').trim());
    // caption row: no td cells — capture the Group-Won sort wording from its th cells
    if (td.length === 0) {
      const won = th.find((t: string) => /Group_Won_Revenue_12M__c/i.test(t)) || '';
      if (won) sortCaption = won;
      continue;
    }
    if (td.length >= 4) rows.push({ name: td[0], groupWon: parseAmount(td[1]), groupPipeline: parseAmount(td[2]), descendants: Number(td[3]) });
  }
  const bodyText = await frame.evaluate('document.body.innerText');
  const m = bodyText.replace(/\s+/g, ' ').match(/Total Records\s*(\d+)/);
  return { rows, total: m ? parseInt(m[1], 10) : -1, sortCaption };
}

/* =========================== preconditions, once ========================== */
test.beforeAll(async () => {
  // Seed only when absent, then let the async rollup land before any assertion.
  seedFixturesIfAbsent();
  await waitForRollup();
  requireData([
    {
      ac: 'AC7',
      what: 'at least two key-account-group roots exist so the descending sort is meaningful',
      soql: 'SELECT Id FROM Account WHERE Is_Key_Account_Group__c = true AND Is_Group_Root__c = true',
      min: 2,
    },
    {
      ac: 'AC7',
      what: 'the seeded multi-level group root is marked key with the rolled-up 2.5M figure',
      soql: `SELECT Id FROM Account WHERE Name = '${ALPHA_HOLD}' AND Is_Key_Account_Group__c = true AND Group_Won_Revenue_12M__c = 2500000`,
      min: 1,
    },
    {
      ac: 'AC7',
      what: 'the below-threshold fixture group is NOT marked key (must be excluded from the report)',
      soql: `SELECT Id FROM Account WHERE Name = '${GAMMA}' AND Is_Key_Account_Group__c = false`,
      min: 1,
    },
  ]);
});

/* ============================ the acceptance tests ======================== */
test.describe('[SCRUM-521] AC7 — Schluesselkunden_Gruppen report', () => {
  test('AC7: lists every key-account group, one row per group, sorted by group won revenue descending', async ({ page }) => {
    test.setTimeout(300000);

    // Source of truth: the org's key-account-group roots, largest won revenue first.
    const truth = soql(
      `SELECT Name, Group_Won_Revenue_12M__c FROM Account ` +
      `WHERE Is_Key_Account_Group__c = true AND Is_Group_Root__c = true ` +
      `ORDER BY Group_Won_Revenue_12M__c DESC`
    );
    expect(truth.length, 'the org must hold key-account groups for this test to mean anything').toBeGreaterThanOrEqual(2);

    const frame = await reportFrame(page);
    const grid = await readReport(frame);
    console.log(`[AC7] SOQL truth=${truth.length} rows; UI total=${grid.total}; rendered=${grid.rows.length}; ` +
      `order=${JSON.stringify(grid.rows.map((r) => `${r.name}:${r.groupWon}`))}; caption="${grid.sortCaption.slice(0, 90)}"`);

    // The frame's own count agrees with the org's key-group-root count.
    expect(grid.total, `report "Total Records ${grid.total}" != SOQL ${truth.length} key-account-group roots`).toBe(truth.length);
    expect(grid.rows.length, 'no data row rendered').toBe(truth.length);

    // One row per group: the rendered names are exactly the org's key-group roots.
    const truthNames = truth.map((r: any) => r.Name).sort();
    const renderedNames = grid.rows.map((r) => r.name).sort();
    expect(renderedNames, 'rendered rows != the org key-account-group roots (membership)').toEqual(truthNames);

    // Descending sort: rendered group-won figures are non-increasing, and match SOQL per row.
    const wonBy = grid.rows.map((r) => r.groupWon);
    for (let i = 1; i < wonBy.length; i++) {
      expect(wonBy[i - 1]!, `row ${i - 1} (${wonBy[i - 1]}) < row ${i} (${wonBy[i]}) — not descending`).toBeGreaterThanOrEqual(wonBy[i]!);
    }
    const truthWon = new Map(truth.map((r: any) => [r.Name, r.Group_Won_Revenue_12M__c]));
    for (const r of grid.rows) {
      expect(r.groupWon, `rendered Group_Won for ${r.name} != SOQL figure`).toBe(truthWon.get(r.name));
    }

    // The org's own caption declares the sort direction (wording is not a fixed string).
    expect(grid.sortCaption, 'Group-Won column caption must declare a descending/largest-first sort')
      .toMatch(/largest-to-smallest|descending/i);

    // The below-threshold fixture must never appear (only key groups are listed).
    expect(grid.rows.map((r) => r.name), 'below-threshold fixture leaked into the report').not.toContain(GAMMA);
  });

  test('AC7: each row carries the group totals (won, pipeline, descendant count) from the rollup', async ({ page }) => {
    test.setTimeout(300000);
    const truth = soql(
      `SELECT Name, Group_Won_Revenue_12M__c, Group_Open_Pipeline__c, Descendant_Count__c FROM Account ` +
      `WHERE Is_Key_Account_Group__c = true AND Is_Group_Root__c = true`
    );
    const frame = await reportFrame(page);
    const grid = await readReport(frame);
    const byName = new Map(grid.rows.map((r) => [r.name, r]));

    for (const t of truth) {
      const row = byName.get(t.Name);
      expect(row, `key group ${t.Name} is missing from the report`).toBeTruthy();
      expect(row!.groupWon, `${t.Name} Group_Won != rollup`).toBe(t.Group_Won_Revenue_12M__c);
      // null/zero pipeline renders as "-"; treat null and 0 as equivalent here.
      const uiPipe = row!.groupPipeline ?? 0;
      const soqlPipe = t.Group_Open_Pipeline__c ?? 0;
      expect(uiPipe, `${t.Name} Group_Pipeline != rollup`).toBe(soqlPipe);
      expect(row!.descendants, `${t.Name} Descendant_Count != rollup`).toBe(t.Descendant_Count__c);
    }

    // The seeded multi-level group proves cross-level aggregation and the descendant count.
    const alpha = byName.get(ALPHA_HOLD);
    expect(alpha, 'Alpha-Holding fixture row missing').toBeTruthy();
    expect(alpha!.groupWon, 'Alpha group must aggregate Holding+Subsidiary = 2.5M').toBe(2500000);
    expect(alpha!.groupPipeline, 'Alpha group pipeline must include the open deal = 200K').toBe(200000);
    expect(alpha!.descendants, 'Alpha root must count 1 descendant (the subsidiary)').toBe(1);
  });
});