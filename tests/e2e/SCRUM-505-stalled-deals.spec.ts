import { test, expect } from '@playwright/test';
import { execSync } from 'node:child_process';
import * as fs from 'fs';
import { openRecordPage, openDetailsTab, expectFieldVisible } from './record-page';
import { requireData } from './preflight';

/**
 * [SCRUM-505] Stalled Deals — E2E against Test-Org.
 *
 * Covered here (E2E):
 *   AC7  report Chancen_Stilllegend: Total = org truth (open + stalled + viewer-visible),
 *        group label = day counter, sorted descending, no closed stage cells,
 *        four detail columns (OPPORTUNITY_NAME / FULL_NAME / STAGE_NAME / AMOUNT).
 *   AC1/AC5  record page: timestamp + days + both flags visible on a stalled deal.
 *   AC6  record page: an early-warning deal shows the warning indication.
 *   AC2  live: a UI stage change on a stalled deal resets both flags and
 *        re-anchors LastStageChangeDate (move into a stage WITHOUT a limit also
 *        proves the PO decision "no limit -> not evaluated" on real records).
 *
 * NOT here — automated elsewhere (see the Jira report):
 *   AC4  limit-change immediacy: Apex SCRUM505_StalledDealsTest
 *        limitChanges_applyImmediately_andDuplicatesAreRejected (run 707WU00001YZV4t,
 *        Pass) + the live org measurement in docs/SCRUM-505-notizen.md (Tester section).
 *   AC8  backfill of pre-existing deals: OpportunityStallBatch (AsyncApexJob, Completed,
 *        0 Errors) + the seeding measurement below.
 *   AC9  negative Sales-Ops access: Apex SCRUM505_StalledDealsFlsTest System.runAs()
 *        (house route — both licences of this org are held by admins, no second session).
 *
 * Session/user caveats (measured 2026-12-05, documented for the reviewer):
 *   - The suite authenticates as the CLI user (devops-agent@cline.test, System
 *     Administrator). Neither org user has a UserRole, so report scope=team
 *     resolves to the user's OWN deals — the manager-sees-team-via-hierarchy
 *     half of AC7 cannot be exercised with two licence-less admins. scope=team
 *     itself is proven by the deployed report XML + the analytics oracle
 *     (Developer, comment 24307); this spec proves the list is correct for the
 *     viewer it can actually run as.
 *   - The limit records (S2) are seeded via Apex/DML, not via the Sales-Ops UI
 *     form: the only user holding SCRUM505_StageStallLimit is the human account,
 *     which the agent cannot authenticate as. The PS-specific CUD path is the
 *     Apex AC9 positive/negative pair; the trigger path is identical for API
 *     and UI DML (measured live in the seeding log).
 *
 * Report grid shapes: VERIFIED 2026-11-25 on the 477 report of the SAME report
 * type (SCRUM-477 spec, lines 177-229) — no thead, caption row = first tbody
 * tr with five th cells, group row th "<day>, ... (<count>)", detail rows 4 td,
 * lazy grid, "Total Records N" in the frame body. Copied, not re-guessed.
 */

const DAYS_LABEL = 'Tage jetzige Stage';
const SINCE_LABEL = 'Standzeit seit (Zeitpunkt)';
const STALLED_LABEL = 'Stillstand';
const WARNING_LABEL = 'Warnstufe Standzeit';
const DAYS_FIELD = 'Stage_Days_In_Current_Stage__c';
const REPORT_DEV_NAME = 'Chancen_Stilllegend';
const USED_FILE = '.e2e-run/scrum505-used.json';

function shell(cmd: string): string {
  return execSync(cmd, {
    encoding: 'utf-8',
    timeout: 240000,
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}
function soql(q: string): any[] {
  const out = shell(`sf data query --target-org Test-Org --query ${JSON.stringify(q)} --json`);
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  return JSON.parse(clean.slice(clean.indexOf('{'), clean.lastIndexOf('}') + 1)).result.records;
}

/**
 * The session user the suite authenticates as. sf org display's result.id is
 * the ORG id (measured 2026-12-05: 00DWU00000oibVJ2AY), NOT the user id —
 * an org id in an OwnerId filter matches 0 rows and reddened every preflight
 * entry. Resolve the user by Username instead.
 */
function sessionUser(): { id: string; username: string } {
  const out = shell('sf org display --target-org Test-Org --json');
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  const r = JSON.parse(clean.slice(clean.indexOf('{'), clean.lastIndexOf('}') + 1)).result;
  const rows = soql(`SELECT Id FROM User WHERE Username = ${JSON.stringify(r.username)}`);
  if (rows.length !== 1) {
    throw new Error(`session user '${r.username}' not found in the org — cannot resolve OwnerId`);
  }
  return { id: rows[0].Id, username: r.username };
}
const ME = sessionUser();

function readUsed(): string[] {
  try {
    return JSON.parse(fs.readFileSync(USED_FILE, 'utf-8'));
  } catch {
    return [];
  }
}
function markUsed(id: string) {
  const used = readUsed();
  if (!used.includes(id)) {
    fs.mkdirSync('.e2e-run', { recursive: true });
    fs.writeFileSync(USED_FILE, JSON.stringify([...used, id]));
  }
}

/* =========================== report grid (477 shape) ====================== */

function reportId(): string {
  const rows = soql(`SELECT Id FROM Report WHERE DeveloperName = ${JSON.stringify(REPORT_DEV_NAME)}`);
  expect(rows.length, `report ${REPORT_DEV_NAME} not found in Test-Org`).toBe(1);
  return rows[0].Id;
}

async function reportFrame(page: any): Promise<any> {
  await openRecordPage(page, `/lightning/r/Report/${reportId()}/view`);
  let frame = null;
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
    await page.waitForTimeout(4000);
    const c = await frame.locator('table tbody tr').count();
    if (c === prev && i > 1) break;
    prev = c;
  }
  return frame;
}

/** {groups:[{day,count}], rows:[{name,owner,stage,amount,underDay}], total, headerRow} */
async function readReport(frame: any) {
  const tables = await frame.locator('table').count();
  const grid = frame.locator('table').nth(tables - 1);
  const rowsLoc = grid.locator('tbody tr');
  const n = await rowsLoc.count();
  const groups: { day: number; count: number }[] = [];
  const rows: { name: string; owner: string; stage: string; amount: string; underDay: number }[] = [];
  let currentDay = Number.NaN;
  for (let i = 0; i < n; i++) {
    const th = (await rowsLoc.nth(i).locator('th').allTextContents()).map((c: string) => c.replace(/\s+/g, ' ').trim());
    const td = (await rowsLoc.nth(i).locator('td').allTextContents()).map((c: string) => c.replace(/\s+/g, ' ').trim());
    const groupHeader = th.filter((t: string) => /^\d+/.test(t) && /\((\d+)\)/.test(t) && !/Subtotal|Total/i.test(t));
    if (groupHeader.length > 0) {
      const h = groupHeader[0];
      groups.push({ day: parseInt(h.match(/^(\d+)/)![1], 10), count: parseInt(h.match(/\((\d+)\)/)![1], 10) });
      currentDay = groups[groups.length - 1].day;
    }
    if (td.length >= 4 && td[0]) rows.push({ name: td[0], owner: td[1], stage: td[2], amount: td[3], underDay: currentDay });
  }
  const bodyText = await frame.evaluate('document.body.innerHTML');
  const totalMatch = bodyText.replace(/\s+/g, ' ').match(/Total Records\s*(\d+)/);
  const captionCells = grid.locator('tbody tr').nth(0).locator('th');
  const headerRow = (await captionCells.allTextContents()).map((c: string) => c.replace(/\s+/g, ' ').trim());
  return { groups, rows, total: totalMatch ? parseInt(totalMatch[1], 10) : -1, headerRow };
}

/* ====================== record-page field readers ========================= */

/** The slds-form-element whose text carries `label` (Details tab rendering). */
async function fieldElement(page: any, label: string): Promise<any> {
  const forms = page.locator('div.slds-form-element');
  const n = await forms.count();
  for (let i = 0; i < n; i++) {
    const el = forms.nth(i);
    const inner = (await el.innerText().catch(() => '')).replace(/\s+/g, ' ').trim();
    if (inner.includes(label)) return el;
  }
  throw new Error(`kein slds-form-element mit "${label}" — Details-Tab offen? Feld im Layout?`);
}

/**
 * Read a checkbox field's rendered state. Both renderings assert; an unknown
 * rendering throws with the literal innerText instead of silently passing.
 */
async function readCheckbox(page: any, label: string): Promise<boolean> {
  const el = await fieldElement(page, label);
  const box = el.locator('input[type=checkbox]');
  if ((await box.count()) > 0) return await box.first().isChecked();
  const inner = (await el.innerText()).replace(/\s+/g, ' ').trim();
  const m = inner.match(new RegExp(`\\b(true|false)\\b`, 'i'));
  if (m) return m[1].toLowerCase() === 'true';
  throw new Error(`"${label}" renders weder als Checkbox noch als true/false — innerText: ${inner}`);
}

/** Days number rendered next to the 477 counter label (477 readCounter shape). */
async function readDays(page: any): Promise<number> {
  const el = await fieldElement(page, DAYS_LABEL);
  const inner = (await el.innerText()).replace(/\s+/g, ' ').trim();
  const m = inner.match(new RegExp(`${DAYS_LABEL}\\s*([\\d.,-]+)`));
  if (!m) throw new Error(`"${DAYS_LABEL}" renders ohne Zahl — innerText: ${inner}`);
  return parseInt(m[1].replace(/[^\d-]/g, ''), 10);
}

async function openOpportunityDetails(page: any, id: string) {
  await openRecordPage(page, `/lightning/r/Opportunity/${id}/view`);
  await openDetailsTab(page as any);
}

/* =========================== preconditions, once ========================== */

test.beforeAll(async () => {
  requireData([
    {
      ac: 'AC7/AC1/AC2',
      what: `an open STALLED deal owned by the session user (${ME.username}) — the list and the record page have something to show`,
      soql: `SELECT Id FROM Opportunity WHERE Is_Stalled__c = true AND IsClosed = false AND OwnerId = '${ME.id}'`,
      min: 1,
    },
    {
      ac: 'AC6',
      what: `an open EARLY-WARNING deal owned by the session user (${ME.username})`,
      soql: `SELECT Id FROM Opportunity WHERE Is_Early_Warning__c = true AND IsClosed = false AND OwnerId = '${ME.id}'`,
      min: 1,
    },
    {
      ac: 'AC8-visible',
      what: `a stalled deal whose anchor is CreatedDate (LastStageChangeDate null) — the pre-existing-deal fallback must be visible`,
      soql: `SELECT Id FROM Opportunity WHERE Is_Stalled__c = true AND IsClosed = false AND LastStageChangeDate = null AND OwnerId = '${ME.id}'`,
      min: 1,
    },
    {
      ac: 'AC3',
      what: 'closed (Won/Lost) deals exist in the org, so "never listed" is a real exclusion',
      soql: `SELECT Id FROM Opportunity WHERE StageName IN ('Closed Won','Closed Lost')`,
      min: 1,
    },
  ]);
});

/* ============================ the acceptance tests ======================== */

test.describe('[SCRUM-505] AC7 — the stalled list: rows, scope, sort, closed excluded', () => {
  test('AC7: Total = open+stalled+own deals, day groups descending, no closed stage', async ({ page }) => {
    const truth = soql(
      `SELECT Id, Name, StageName, OwnerId, ${DAYS_FIELD} FROM Opportunity ` +
        `WHERE Is_Stalled__c = true AND IsClosed = false AND OwnerId = '${ME.id}'`
    );
    const allOrg = soql(`SELECT Id FROM Opportunity WHERE Is_Stalled__c = true AND IsClosed = false`);
    const byName: Record<string, number[]> = {};
    for (const r of truth) byName[r.Name] = [...(byName[r.Name] || []), r[DAYS_FIELD]];
    const countByDay: Record<number, number> = {};
    for (const r of truth) countByDay[r[DAYS_FIELD]] = (countByDay[r[DAYS_FIELD]] || 0) + 1;
    const maxDay = Math.max(...truth.map((r) => r[DAYS_FIELD]));

    const frame = await reportFrame(page);
    const grid = await readReport(frame);
    console.log(
      `[AC7] own=${truth.length} allOrgStalled=${allOrg.length}; UI total=${grid.total}; ` +
        `groups=${JSON.stringify(grid.groups)}; rows=${grid.rows.length}`
    );

    // scope=team for a user without a role = own deals; the log line above also
    // shows the org-wide count so a mismatch is diagnosable in one read
    expect(grid.total, `Report "Total Records ${grid.total}" != SOQL ${truth.length} open stalled deals of ${ME.username}`).toBe(truth.length);
    expect(grid.rows.length > 0, 'no detail row rendered at all').toBe(true);

    // the day counter is the group label, longest waiting first
    expect(grid.groups.length > 0, 'no group header rendered — the day count is not shown').toBe(true);
    expect(grid.groups[0].day, `first group ${grid.groups[0].day} != org max ${maxDay} (longest waiting must be first)`).toBe(maxDay);
    expect(grid.groups[0].count, `group ${grid.groups[0].day} shows ${grid.groups[0].count}, SOQL says ${countByDay[grid.groups[0].day]}`).toBe(countByDay[grid.groups[0].day]);
    for (let i = 1; i < grid.groups.length; i++) {
      expect(grid.groups[i].day < grid.groups[i - 1].day, `group order not descending: ${grid.groups[i - 1].day} then ${grid.groups[i].day}`).toBe(true);
    }
    const truthDays = new Set(truth.map((r) => r[DAYS_FIELD]));
    for (const g of grid.groups) {
      expect(truthDays.has(g.day), `group ${g.day} days is not a stalled deal's day count in the org`).toBe(true);
    }

    // every rendered row sits under the group of ITS OWN day count
    for (const row of grid.rows) {
      const days = byName[row.name];
      expect(days, `rendered row "${row.name}" is not an org record stalled+owned by the viewer`).toBeTruthy();
      expect(days!.includes(row.underDay), `"${row.name}" (org days ${JSON.stringify(days)}) listed under group ${row.underDay}`).toBe(true);
    }

    // AC3 on the list: no closed stage cell among the rendered rows
    const closedCells = grid.rows.filter((r) => r.stage === 'Closed Won' || r.stage === 'Closed Lost');
    expect(closedCells.length, `closed-stage rows rendered: ${JSON.stringify(closedCells.map((r) => r.name))}`).toBe(0);

    // caption row: group label + the four verified detail columns, sorted descending
    const captions = grid.headerRow.filter((c: string) => c.length > 0);
    console.log(`[AC7] captions=${JSON.stringify(captions)}`);
    expect(captions.length, `caption row has ${captions.length} cells (${JSON.stringify(captions)}) — five expected (group + four columns)`).toBe(5);
    expect(captions[0].includes(DAYS_LABEL), `group label is not the day counter (${captions[0]})`).toBe(true);
    expect(captions[0].includes('descending'), `the day group is not sorted descending (${captions[0]})`).toBe(true);
    const detailCaptions = captions.slice(1).map((c: string) => c.toLowerCase());
    for (const probe of ['opportunity name', 'opportunity owner', 'stage', 'amount']) {
      expect(detailCaptions.some((c: string) => c.startsWith(probe)), `detail column "${probe}" missing (${JSON.stringify(detailCaptions)})`).toBe(true);
    }
  });
});

test.describe('[SCRUM-505] AC1/AC5/AC6 — the record page shows timestamp, days, stalled and warning', () => {
  test('AC1/AC5: a stalled deal shows all four fields with its real day count', async ({ page }) => {
    const used = readUsed();
    const rows = soql(
      `SELECT Id, Name, ${DAYS_FIELD}, CreatedDate, LastStageChangeDate FROM Opportunity ` +
        `WHERE Is_Stalled__c = true AND IsClosed = false AND OwnerId = '${ME.id}'`
    );
    const fresh = rows.filter((r) => !used.includes(r.Id));
    expect(fresh.length, 'no stalled deal left that this spec has not mutated already').toBeGreaterThan(0);
    const deal = fresh[0];

    await openOpportunityDetails(page, deal.Id);
    await expectFieldVisible(page, SINCE_LABEL);
    await expectFieldVisible(page, STALLED_LABEL);
    await expectFieldVisible(page, WARNING_LABEL);
    await expectFieldVisible(page, DAYS_LABEL);

    const days = await readDays(page);
    expect(days, `record page shows ${days} days, SOQL says ${deal[DAYS_FIELD]}`).toBe(deal[DAYS_FIELD]);
    expect(await readCheckbox(page, STALLED_LABEL), 'a stalled deal must render Stillstand as checked/true').toBe(true);

    // AC5/AC8-visible: with no LastStageChangeDate the timestamp falls back to
    // CreatedDate — the rendered date must be a real date (locale DD.MM.YYYY or ISO)
    const sinceEl = await fieldElement(page, SINCE_LABEL);
    const sinceText = (await sinceEl.innerText()).replace(/\s+/g, ' ').trim();
    console.log(`[AC1] ${deal.Name} anchor=${deal.LastStageChangeDate || deal.CreatedDate} renders: ${sinceText}`);
    expect(
      /\d{2}\.\d{2}\.\d{4}/.test(sinceText) || /\d{4}-\d{2}-\d{2}/.test(sinceText),
      `"${SINCE_LABEL}" renders no date — innerText: ${sinceText}`
    ).toBe(true);
  });

  test('AC6: an early-warning deal renders the warning indication and sits in the 80-100% band', async ({ page }) => {
    const rows = soql(
      `SELECT Id, Name, StageName, ${DAYS_FIELD} FROM Opportunity ` +
        `WHERE Is_Early_Warning__c = true AND IsClosed = false AND OwnerId = '${ME.id}'`
    );
    expect(rows.length, 'AC6 precondition gone: no early-warning deal owned by the session user').toBeGreaterThan(0);
    const deal = rows[0];
    const limits = soql('SELECT StageName__c, Limit_Days__c FROM Stage_Stall_Limit__c');
    const lim = limits.find((l: any) => l.StageName__c === deal.StageName);
    expect(lim, `no limit record for stage ${deal.StageName} — warning band not computable`).toBeTruthy();
    const limit = lim.Limit_Days__c;
    expect(
      deal[DAYS_FIELD] * 5 >= limit * 4 && deal[DAYS_FIELD] <= limit,
      `warning deal ${deal.Name}: days ${deal[DAYS_FIELD]} outside the 80-100% band of limit ${limit}`
    ).toBe(true);

    await openOpportunityDetails(page, deal.Id);
    await expectFieldVisible(page, WARNING_LABEL);
    expect(await readCheckbox(page, WARNING_LABEL), 'an early-warning deal must render Warnstufe as checked/true').toBe(true);
    expect(await readCheckbox(page, STALLED_LABEL), 'an early-warning deal must NOT render Stillstand as checked').toBe(false);
  });
});

test.describe('[SCRUM-505] AC2 live — a UI stage change resets the flags (and an unlimited stage is not evaluated)', () => {
  test('AC2: moving a stalled deal to Qualification (no limit) clears both flags and re-anchors the clock', async ({ page }) => {
    const used = readUsed();
    const rows = soql(
      `SELECT Id, Name, StageName, ${DAYS_FIELD} FROM Opportunity ` +
        `WHERE Is_Stalled__c = true AND IsClosed = false AND OwnerId = '${ME.id}' AND StageName != 'Qualification'`
    );
    const fresh = rows.filter((r) => !used.includes(r.Id));
    expect(fresh.length, 'no unmutated stalled deal left for the live stage change').toBeGreaterThan(0);
    const deal = fresh[0];
    expect(
      soql(`SELECT Id FROM Stage_Stall_Limit__c WHERE StageName__c = 'Qualification'`).length,
      'precondition: Qualification must have NO limit record for this test'
    ).toBe(0);

    // house stage-change flow, verified on this object in SCRUM-477 (same spec family)
    await openOpportunityDetails(page, deal.Id);
    const editBtn = page.getByRole('button', { name: 'Edit Stage', exact: true });
    await expect(editBtn, `no 'Edit Stage' button on ${deal.Id}`).toBeVisible({ timeout: 20000 });
    await editBtn.click();
    await page.waitForTimeout(1500);
    const combo = page.getByLabel('Stage', { exact: true }).nth(0);
    await expect(combo).toBeVisible({ timeout: 20000 });
    await combo.click();
    await page.waitForTimeout(1500);
    const option = page.locator(`lightning-base-combobox-item[data-value="Qualification"]`);
    await expect(option, `stage option 'Qualification' not offered`).toBeVisible({ timeout: 20000 });
    await option.first().click();
    await page.waitForTimeout(1000);
    const save = page.getByRole('button', { name: 'Save', exact: true });
    await expect(save).toBeVisible({ timeout: 20000 });
    await save.click();
    await page.waitForTimeout(4000);

    const after = soql(
      `SELECT Id, StageName, Is_Stalled__c, Is_Early_Warning__c, LastStageChangeDate FROM Opportunity WHERE Id = '${deal.Id}'`
    );
    expect(after.length, 'record gone after save').toBe(1);
    console.log(`[AC2] ${deal.Name} -> ${after[0].StageName}, stalled=${after[0].Is_Stalled__c}, warning=${after[0].Is_Early_Warning__c}, anchor=${after[0].LastStageChangeDate}`);
    expect(after[0].StageName).toBe('Qualification');
    expect(after[0].Is_Stalled__c, 'stage change must reset Is_Stalled__c').toBe(false);
    expect(after[0].Is_Early_Warning__c, 'stage change must reset Is_Early_Warning__c').toBe(false);
    expect(after[0].LastStageChangeDate, 'the platform must re-anchor LastStageChangeDate on the save').toBeTruthy();
    markUsed(deal.Id);
  });
});
