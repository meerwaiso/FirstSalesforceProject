import { test, expect } from '@playwright/test';
import { execSync } from 'node:child_process';
import * as fs from 'fs';
import { openRecordPage, openDetailsTab, expectFieldVisible } from './record-page';
import { requireData } from './preflight';

/**
 * [SCRUM-506] Decision Maker on high-value deals — E2E against Test-Org.
 *
 * Covered here (E2E):
 *   AC5  Sales-Ops edits the rule record THROUGH THE UI (inline edit, threshold
 *        250000 -> 300000 -> back): the after-trigger recompute lands in the
 *        same save — Missing count follows the new threshold immediately,
 *        no IT, no deploy. The record itself is seeded via Apex DML (S2,
 *        505-precedent: the trigger path is identical for API and UI DML,
 *        measured live in the 505 seeding log; the PS-gated CUD path is the
 *        Apex FLS class F2/F3 — both org licences are held by admins).
 *   AC2  the gate blocks a UI stage move into Negotiation/Review above the
 *        threshold without a DM — the German message is DUMPED and asserted
 *        on fragments (never wording from recall), and the record does not move.
 *   AC3  below the threshold the same move succeeds (no gate).
 *   AC1  linking a DM contact (Apex DML — trigger fires identically) updates
 *        the indicators via the queueable hop; the record page renders all
 *        three fields with the contact name (UI polling, never networkidle).
 *   AC4  with a DM recorded the same late-stage move succeeds.
 *   AC6  removing the DM marks the deal (Missing=true, Has=false) and does
 *        NOT push the stage back.
 *   AC10 closing an above-threshold deal without a DM succeeds (never gated)
 *        and resets all three flags.
 *   AC7/AC8 the report Chancen_Ohne_Decision_Maker: Total = viewer-visible
 *        truth (scope=team without a role = own deals — 505-precedent, spec
 *        lines 29-36), amount groups with the platform's own descending sort
 *        caption, largest group count = org max, Won/Lost excluded.
 *   AC9  attribution invariant: count(Has=true) == count(deals with a DM OCR),
 *        paired with a live control (Missing count > 0) against zero-blindness.
 *
 * NOT here — automated elsewhere (see the Jira report):
 *   AC3 boundaries (== threshold gated, threshold-0.01 not, null amount not,
 *        stage before start not, no rule record not): Apex T2.
 *   AC4 role changed away -> blocked again: Apex T4.
 *   AC5 negative (a user without the Rule PS cannot CUD the record): Apex FLS
 *        F2/F3 — impossible in the UI, both licences are System Administrators.
 *   AC6 queueable wiring counter: Apex T6/F0 probe (system-mode write).
 *   AC9 backfill of pre-existing deals: OpportunityDecisionMakerBackfillBatch
 *        (AsyncApexJob 707WU00001YbDNQYA3, Completed, 0 Errors — Developer S3)
 *        + the attribution invariant asserted live above.
 *
 * Cache finding (measured 2026-12-05, docs/SCRUM-506-notizen-tester.md):
 *   DecisionMakerService.loadRule() caches per transaction. A transaction that
 *   reads the rule as absent BEFORE the rule is created recomputes with the
 *   stale null — unreachable through UI/API user paths (creating the rule is
 *   its own transaction), but the seed below therefore inserts fixtures and
 *   the rule in TWO separate sf apex run transactions, exactly like the real
 *   S2 flow.
 *
 * Report grid shapes: the 477/505 family (no thead, caption row = first tbody
 * tr with th cells, group row th carries "(count)", lazy grid, "Total Records N"
 * in the frame body) — copied from SCRUM-505-stalled-deals.spec.ts, adapted:
 * the group field here is AMOUNT (not a day counter) and AMOUNT is NOT a
 * detail column (platform forbids column+grouping on the same field), so the
 * caption row carries the group cell + THREE detail columns.
 */

const THRESHOLD = 250000;
const HAS_LABEL = 'Hat Decision Maker';
const NAMES_LABEL = 'Decision Maker(s)';
const MISSING_LABEL = 'Decision Maker fehlt';
const REPORT_DEV_NAME = 'Chancen_Ohne_Decision_Maker';
const DM_LAST_NAME = 'TEST-SCRUM-506-DM';
const GATE_NAME = 'TEST-SCRUM-506-GATE';
const BELOW_NAME = 'TEST-SCRUM-506-BELOW';
const CLOSE_NAME = 'TEST-SCRUM-506-CLOSE';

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
function soqlCount(q: string): number {
  // SELECT COUNT() puts the number in result.totalSize with records EMPTY
  // (house fact) — never index records here.
  const out = shell(`sf data query --target-org Test-Org --query ${JSON.stringify(q)} --json`);
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  return JSON.parse(clean.slice(clean.indexOf('{'), clean.lastIndexOf('}') + 1)).result.totalSize;
}

/** The session user the suite authenticates as (sf org display result.id is the ORG id — house fact). */
function sessionUser(): { id: string; username: string } {
  const out = shell('sf org display --target-org Test-Org --json');
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  const r = JSON.parse(clean.slice(clean.indexOf('{'), clean.lastIndexOf('}') + 1)).result;
  const rows = soql(`SELECT Id FROM User WHERE Username = '${r.username}'`);
  if (rows.length !== 1) throw new Error(`session user '${r.username}' not found in the org`);
  return { id: rows[0].Id, username: r.username };
}
const ME = sessionUser();

/** Run anonymous Apex in ONE transaction via --file (no -q quoting traps). Throws on failure. */
function apex(code: string, tag: string): void {
  fs.mkdirSync('.e2e-run', { recursive: true });
  const f = `.e2e-run/apex506-${tag}.apex`;
  fs.writeFileSync(f, code);
  const out = shell(`sf apex run --target-org Test-Org --file ${f} --json`);
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  const parsed = JSON.parse(clean.slice(clean.indexOf('{'), clean.lastIndexOf('}') + 1));
  const res = parsed.result || {};
  if (!res.success) {
    const exc = (res.exceptions || []).map((e: any) => `${e.message}\n${(e.stackTrace || '').slice(0, 600)}`).join('\n---\n');
    throw new Error(`Apex [${tag}] failed: ${exc || JSON.stringify(res).slice(0, 400)}`);
  }
}

/* ====================== fixtures: sweep + seed (2 transactions) =========== */

const SWEEP_AND_FIXTURES = `
// sweep previous runs — children before parents (house teardown rule)
List<Opportunity> oldOpps = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-SCRUM-506-%'];
if (!oldOpps.isEmpty()) {
    List<OpportunityContactRole> oldOcrs = [SELECT Id FROM OpportunityContactRole WHERE OpportunityId IN :oldOpps];
    if (!oldOcrs.isEmpty()) { delete oldOcrs; }
    delete oldOpps;
}
List<Contact> oldContacts = [SELECT Id FROM Contact WHERE LastName = '${DM_LAST_NAME}'];
if (!oldContacts.isEmpty()) { delete oldContacts; }
List<Decision_Maker_Rule__c> oldRules = [SELECT Id FROM Decision_Maker_Rule__c];
if (!oldRules.isEmpty()) { delete oldRules; }
// DM contact + fixtures, inserted BEFORE the rule exists (gate cannot block them)
Contact dm = new Contact(FirstName = 'Max', LastName = '${DM_LAST_NAME}');
insert dm;
Opportunity gate = new Opportunity(Name = '${GATE_NAME}', StageName = 'Proposal/Price Quote', Amount = 600000, CloseDate = Date.today().addDays(30));
Opportunity below = new Opportunity(Name = '${BELOW_NAME}', StageName = 'Proposal/Price Quote', Amount = 1000, CloseDate = Date.today().addDays(30));
Opportunity close = new Opportunity(Name = '${CLOSE_NAME}', StageName = 'Proposal/Price Quote', Amount = 300000, CloseDate = Date.today().addDays(30));
insert new Opportunity[] { gate, below, close };
`;

// OWN transaction (S2 shape): the after-trigger recompute must see the rule via
// a FRESH loadRule() cache — same transaction as a prior null read would not.
const INSERT_RULE = `
insert new Decision_Maker_Rule__c(Amount_Threshold__c = ${THRESHOLD}, Start_Stage__c = 'Negotiation/Review');
`;

const OCR_INSERT = `
Opportunity o = [SELECT Id FROM Opportunity WHERE Name = '${GATE_NAME}' LIMIT 1];
Contact c = [SELECT Id FROM Contact WHERE LastName = '${DM_LAST_NAME}' LIMIT 1];
insert new OpportunityContactRole(OpportunityId = o.Id, ContactId = c.Id, Role = 'Decision Maker');
`;

const OCR_DELETE = `
Opportunity o = [SELECT Id FROM Opportunity WHERE Name = '${GATE_NAME}' LIMIT 1];
Contact c = [SELECT Id FROM Contact WHERE LastName = '${DM_LAST_NAME}' LIMIT 1];
List<OpportunityContactRole> ocrs = [SELECT Id FROM OpportunityContactRole WHERE OpportunityId = :o.Id AND ContactId = :c.Id AND Role = 'Decision Maker'];
delete ocrs;
`;

const SWEEP_AFTER = `
List<Opportunity> oldOpps = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-SCRUM-506-%'];
if (!oldOpps.isEmpty()) {
    List<OpportunityContactRole> oldOcrs = [SELECT Id FROM OpportunityContactRole WHERE OpportunityId IN :oldOpps];
    if (!oldOcrs.isEmpty()) { delete oldOcrs; }
    delete oldOpps;
}
List<Contact> oldContacts = [SELECT Id FROM Contact WHERE LastName = '${DM_LAST_NAME}'];
if (!oldContacts.isEmpty()) { delete oldContacts; }
// the rule record STAYS: S2 target state — the rule is active in Test-Org
`;

/* ====================== record-page field readers (505 shape) ============= */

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

async function readCheckbox(page: any, label: string): Promise<boolean> {
  const el = await fieldElement(page, label);
  const box = el.locator('input[type=checkbox]');
  if ((await box.count()) > 0) return await box.first().isChecked();
  const inner = (await el.innerText()).replace(/\s+/g, ' ').trim();
  const m = inner.match(new RegExp(`\\b(true|false)\\b`, 'i'));
  if (m) return m[1].toLowerCase() === 'true';
  throw new Error(`"${label}" renders weder als Checkbox noch als true/false — innerText: ${inner}`);
}

async function openOpportunityDetails(page: any, id: string) {
  await openRecordPage(page, `/lightning/r/Opportunity/${id}/view`);
  await openDetailsTab(page as any);
}

/**
 * The verified house stage-change flow (SCRUM-505 spec, verified on THIS
 * object in SCRUM-477): Edit Stage -> Stage combobox -> option -> Save.
 * Returns the page's body text right after the save (for the gate-message
 * dump — never assert wording from recall).
 */
async function uiStageChange(page: any, dealId: string, targetStage: string): Promise<string> {
  await openOpportunityDetails(page, dealId);
  const editBtn = page.getByRole('button', { name: 'Edit Stage', exact: true });
  await expect(editBtn, `no 'Edit Stage' button on ${dealId}`).toBeVisible({ timeout: 20000 });
  await editBtn.click();
  await page.waitForTimeout(1500);
  const combo = page.getByLabel('Stage', { exact: true }).nth(0);
  await expect(combo).toBeVisible({ timeout: 20000 });
  await combo.click();
  await page.waitForTimeout(1500);
  const option = page.locator(`lightning-base-combobox-item[data-value="${targetStage}"]`);
  await expect(option, `stage option '${targetStage}' not offered`).toBeVisible({ timeout: 20000 });
  await option.first().click();
  await page.waitForTimeout(1000);
  const save = page.getByRole('button', { name: 'Save', exact: true });
  await expect(save).toBeVisible({ timeout: 20000 });
  await save.click();
  await page.waitForTimeout(4000);
  return (await page.evaluate(() => document.body.innerText)).replace(/\s+/g, ' ');
}

/** Poll the flags through SOQL until Has matches (queueable hop is async). */
async function pollFlags(dealId: string, wantHas: boolean, timeoutMs = 90000): Promise<any> {
  const deadline = Date.now() + timeoutMs;
  let last: any = null;
  while (Date.now() < deadline) {
    const rows = soql(
      `SELECT Has_Decision_Maker__c, Decision_Maker_Names__c, Is_Decision_Maker_Missing__c, StageName FROM Opportunity WHERE Id = '${dealId}'`
    );
    last = rows[0];
    if (last.Has_Decision_Maker__c === wantHas) return last;
    await new Promise((r) => setTimeout(r, 3000));
  }
  throw new Error(`queueable hop timed out after ${timeoutMs}ms — last state: ${JSON.stringify(last)}`);
}

/* =========================== report grid (477/505 shape) ================== */

function reportId(): string {
  const rows = soql(`SELECT Id FROM Report WHERE DeveloperName = '${REPORT_DEV_NAME}'`);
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

/** {groups:[{header,count}], rows:[{name,owner,stage}], total, headerRow} */
async function readReport(frame: any) {
  const tables = await frame.locator('table').count();
  const grid = frame.locator('table').nth(tables - 1);
  const rowsLoc = grid.locator('tbody tr');
  const n = await rowsLoc.count();
  const groups: { header: string; count: number }[] = [];
  const rows: { name: string; owner: string; stage: string }[] = [];
  for (let i = 0; i < n; i++) {
    const th = (await rowsLoc.nth(i).locator('th').allTextContents()).map((c: string) => c.replace(/\s+/g, ' ').trim());
    const td = (await rowsLoc.nth(i).locator('td').allTextContents()).map((c: string) => c.replace(/\s+/g, ' ').trim());
    const groupHeader = th.filter((t: string) => /\((\d+)\)/.test(t) && !/Subtotal|Total/i.test(t));
    if (groupHeader.length > 0) {
      groups.push({ header: groupHeader[0], count: parseInt(groupHeader[0].match(/\((\d+)\)/)![1], 10) });
    }
    if (td.length >= 3 && td[0]) rows.push({ name: td[0], owner: td[1], stage: td[2] });
  }
  const bodyText = await frame.evaluate('document.body.innerHTML');
  const totalMatch = bodyText.replace(/\s+/g, ' ').match(/Total Records\s*(\d+)/);
  const captionCells = grid.locator('tbody tr').nth(0).locator('th');
  const headerRow = (await captionCells.allTextContents()).map((c: string) => c.replace(/\s+/g, ' ').trim());
  return { groups, rows, total: totalMatch ? parseInt(totalMatch[1], 10) : -1, headerRow };
}

/* =========================== preconditions, once ========================== */

let gateId = '';
let belowId = '';
let closeId = '';
let ruleId = '';

test.beforeAll(() => {
  apex(SWEEP_AND_FIXTURES, 'sweep');
  apex(INSERT_RULE, 'rule'); // own transaction — fresh loadRule() cache (S2 shape)

  const opps = soql(`SELECT Id, Name FROM Opportunity WHERE Name LIKE 'TEST-SCRUM-506-%'`);
  gateId = opps.find((o) => o.Name === GATE_NAME)?.Id || '';
  belowId = opps.find((o) => o.Name === BELOW_NAME)?.Id || '';
  closeId = opps.find((o) => o.Name === CLOSE_NAME)?.Id || '';
  ruleId = soql(`SELECT Id FROM Decision_Maker_Rule__c`)[0]?.Id || '';

  requireData([
    { ac: 'AC2/AC1/AC4/AC6', what: `open GATE fixture (${GATE_NAME}) above threshold, no DM`, soql: `SELECT Id FROM Opportunity WHERE Name = '${GATE_NAME}' AND IsClosed = false AND Amount >= ${THRESHOLD} AND Has_Decision_Maker__c = false` },
    { ac: 'AC3', what: `open BELOW fixture (${BELOW_NAME}) under threshold`, soql: `SELECT Id FROM Opportunity WHERE Name = '${BELOW_NAME}' AND IsClosed = false AND Amount < ${THRESHOLD}` },
    { ac: 'AC10', what: `open CLOSE fixture (${CLOSE_NAME}) above threshold`, soql: `SELECT Id FROM Opportunity WHERE Name = '${CLOSE_NAME}' AND IsClosed = false AND Amount >= ${THRESHOLD}` },
    { ac: 'AC5', what: 'exactly one rule record with threshold 250000', soql: `SELECT Id FROM Decision_Maker_Rule__c WHERE Amount_Threshold__c = ${THRESHOLD} AND Start_Stage__c = 'Negotiation/Review'` },
    { ac: 'AC7-control', what: 'Missing flag mechanism is alive (control against zero-blindness)', soql: `SELECT Id FROM Opportunity WHERE Is_Decision_Maker_Missing__c = true`, min: 1 },
    { ac: 'AC1', what: 'the DM contact fixture exists', soql: `SELECT Id FROM Contact WHERE LastName = '${DM_LAST_NAME}'` },
  ]);
  expect(gateId && belowId && closeId && ruleId, 'fixture ids unresolved').toBeTruthy();
});

test.afterAll(() => {
  try {
    apex(SWEEP_AFTER, 'sweep-after');
  } catch (e: any) {
    console.log(`[afterAll] sweep failed (beforeAll sweeps again next run): ${e.message}`);
  }
});

/* ============================ the acceptance tests ======================== */

test.describe('[SCRUM-506] AC5 — Sales-Ops edits the rule in the UI: immediate effect, no IT', () => {
  /**
   * Probe-verified 2026-12-05 (scratch/probe506-edit.js): the currency field's
   * inline-edit input carries NO label association — getByLabel('Schwellwert')
   * resolves 0 — it is reached by name: input[name="Amount_Threshold__c"],
   * inside the record page's shadow root (Playwright locators pierce it).
   * Value renders unformatted ("250000"); fill('300000') lands clean; Cancel
   * exits the edit mode. The house startInlineEdit() helper cannot be used
   * here (it asserts a single label-bound input).
   */
  async function editThreshold(page: any, value: string) {
    const editBtn = page.getByRole('button', { name: 'Edit Schwellwert' });
    await expect(editBtn, `no 'Edit Schwellwert' button on rule ${ruleId}`).toBeVisible({ timeout: 15000 });
    await editBtn.click();
    const input = page.locator('input[name="Amount_Threshold__c"]');
    await expect(input, 'the threshold input did not open').toBeVisible({ timeout: 15000 });
    await input.fill(value);
    // 505-verified pattern (SCRUM-505 spec, stage-change flow): POLL for the
    // button. The house saveInlineEdit() uses locator.isVisible() — a
    // point-in-time check — which returned false right after fill while the
    // button was still rendering; the failure screenshot (test-results,
    // AC5 run 2026-12-05) shows Save fully painted ~10 s later.
    const save = page.getByRole('button', { name: 'Save', exact: true });
    await expect(save, 'the inline-edit Save button did not render after fill').toBeVisible({ timeout: 15000 });
    await save.click();
    await page.waitForTimeout(3000);
  }

  test('AC5: threshold edit through the record UI recomputes every open deal in the same save', async ({ page }) => {
    const baseline = soqlCount(`SELECT COUNT() FROM Opportunity WHERE IsClosed = false AND Is_Decision_Maker_Missing__c = true`);
    const expected250 = soqlCount(`SELECT COUNT() FROM Opportunity WHERE IsClosed = false AND Amount >= ${THRESHOLD}`);
    expect(baseline, `S2 read-back: Missing count after rule creation != independently computed expectation`).toBe(expected250);
    console.log(`[AC5] baseline Missing=${baseline} == open>=${THRESHOLD} (no DM OCRs yet) — recompute landed on rule creation`);

    await openRecordPage(page, `/lightning/r/Decision_Maker_Rule__c/${ruleId}/view`);
    await editThreshold(page, '300000');

    const after300 = soqlCount(`SELECT COUNT() FROM Opportunity WHERE IsClosed = false AND Is_Decision_Maker_Missing__c = true`);
    const expected300 = soqlCount(`SELECT COUNT() FROM Opportunity WHERE IsClosed = false AND Amount >= 300000`);
    console.log(`[AC5] after UI edit to 300000: Missing=${after300}, expected=${expected300}`);
    expect(after300, 'threshold edit must take effect immediately (AC5)').toBe(expected300);
    expect(expected300, 'sanity: 300000 must exclude the 250000/270000 deals').toBeLessThan(expected250);

    // revert through the UI — later tests assume 250000
    await editThreshold(page, '250000');
    const after250 = soqlCount(`SELECT COUNT() FROM Opportunity WHERE IsClosed = false AND Is_Decision_Maker_Missing__c = true`);
    expect(after250, 'revert must restore the baseline').toBe(expected250);
  });
});

test.describe('[SCRUM-506] AC2/AC3 — the gate: blocked above threshold, free below it', () => {
  test('AC2: moving GATE (600000, no DM) into Negotiation/Review is blocked with the German message', async ({ page }) => {
    const body = await uiStageChange(page, gateId, 'Negotiation/Review');
    console.log(`[AC2] body after gated save (first 1200 chars): ${body.slice(0, 1200)}`);
    expect(body, 'the gate error message is not rendered anywhere on the page').toContain('blockiert');
    expect(body, 'the message must name the decision-maker remedy').toContain('Decision Maker');
    const after = soql(`SELECT StageName FROM Opportunity WHERE Id = '${gateId}'`);
    expect(after[0].StageName, 'a blocked save must not move the record').toBe('Proposal/Price Quote');
  });

  test('AC3: moving BELOW (1000 < threshold) into Negotiation/Review succeeds — not gated', async ({ page }) => {
    const body = await uiStageChange(page, belowId, 'Negotiation/Review');
    expect(body, 'a below-threshold move must not produce the gate error').not.toContain('blockiert');
    const after = soql(`SELECT StageName FROM Opportunity WHERE Id = '${belowId}'`);
    expect(after[0].StageName, 'the below-threshold move must land').toBe('Negotiation/Review');
  });
});

test.describe('[SCRUM-506] AC1/AC9 — linking a DM updates the indicators (queueable hop) and the page shows them', () => {
  test('AC1: DM contact linked via OCR -> flags update asynchronously -> record page renders all three', async ({ page }) => {
    apex(OCR_INSERT, 'ocr-insert');

    // queueable hop: poll, never assert instantly after the DML
    const f = await pollFlags(gateId, true);
    console.log(`[AC1] flags after hop: Has=${f.Has_Decision_Maker__c} Names=${f.Decision_Maker_Names__c} Missing=${f.Is_Decision_Maker_Missing__c}`);
    expect(f.Decision_Maker_Names__c, 'the names field must carry the DM contact').toContain(DM_LAST_NAME);
    expect(f.Is_Decision_Maker_Missing__c, 'a deal WITH a DM is never marked missing').toBe(false);

    // AC9 attribution invariant, live: Has=true count == deals with a DM OCR
    const hasTrue = soqlCount(`SELECT COUNT() FROM Opportunity WHERE Has_Decision_Maker__c = true`);
    const withDm = soqlCount(`SELECT COUNT() FROM Opportunity WHERE Id IN (SELECT OpportunityId FROM OpportunityContactRole WHERE Role = 'Decision Maker')`);
    expect(hasTrue, 'every Has=true must trace to exactly one DM-OCR-bearing deal').toBe(withDm);
    expect(hasTrue).toBe(1);

    // UI: the record page renders the indicators
    await openOpportunityDetails(page, gateId);
    await expectFieldVisible(page, HAS_LABEL);
    await expectFieldVisible(page, NAMES_LABEL);
    await expectFieldVisible(page, MISSING_LABEL);
    expect(await readCheckbox(page, HAS_LABEL), 'record page must show Hat Decision Maker = true').toBe(true);
    expect(await readCheckbox(page, MISSING_LABEL), 'a deal with a DM must not render the missing marker').toBe(false);
    const namesEl = await fieldElement(page, NAMES_LABEL);
    const namesText = (await namesEl.innerText()).replace(/\s+/g, ' ');
    console.log(`[AC1] names field renders: ${namesText}`);
    expect(namesText, 'the record page must show WHO the decision maker is').toContain(DM_LAST_NAME);
  });
});

test.describe('[SCRUM-506] AC4/AC6 — allowed with a DM; removal marks without pushback', () => {
  test('AC4: with a DM recorded, the same late-stage move now succeeds', async ({ page }) => {
    const body = await uiStageChange(page, gateId, 'Negotiation/Review');
    expect(body, 'a move WITH a DM must not produce the gate error').not.toContain('blockiert');
    const after = soql(`SELECT StageName, Has_Decision_Maker__c FROM Opportunity WHERE Id = '${gateId}'`);
    expect(after[0].StageName, 'the gated move must land once a DM is recorded').toBe('Negotiation/Review');
    expect(after[0].Has_Decision_Maker__c).toBe(true);
  });

  test('AC6: removing the DM marks the deal and does NOT push the stage back', async ({ page }) => {
    apex(OCR_DELETE, 'ocr-delete');

    const f = await pollFlags(gateId, false);
    console.log(`[AC6] after removal: Has=${f.Has_Decision_Maker__c} Missing=${f.Is_Decision_Maker_Missing__c} Stage=${f.StageName}`);
    expect(f.Is_Decision_Maker_Missing__c, 'a late-stage deal above threshold without DM must be marked').toBe(true);
    expect(f.StageName, 'removal must NOT push the stage back (AC6)').toBe('Negotiation/Review');

    await openOpportunityDetails(page, gateId);
    expect(await readCheckbox(page, MISSING_LABEL), 'record page must render the missing marker').toBe(true);
    expect(await readCheckbox(page, HAS_LABEL), 'record page must render Hat Decision Maker = false').toBe(false);
  });
});

test.describe('[SCRUM-506] AC10 — closing is never gated and resets the flags', () => {
  test('AC10: CLOSE (300000, no DM, Missing=true) closes as Won; all three flags reset', async ({ page }) => {
    const pre = soql(`SELECT Is_Decision_Maker_Missing__c FROM Opportunity WHERE Id = '${closeId}'`);
    expect(pre[0].Is_Decision_Maker_Missing__c, 'precondition: the deal must be marked missing before close').toBe(true);

    await uiStageChange(page, closeId, 'Closed Won');
    const after = soql(`SELECT IsClosed, StageName, Has_Decision_Maker__c, Decision_Maker_Names__c, Is_Decision_Maker_Missing__c FROM Opportunity WHERE Id = '${closeId}'`);
    console.log(`[AC10] after close: ${JSON.stringify(after[0])}`);
    expect(after[0].IsClosed, 'closing an above-threshold deal without DM must succeed (never gated)').toBe(true);
    expect(after[0].StageName).toBe('Closed Won');
    expect(after[0].Has_Decision_Maker__c, 'closed deals carry no DM flag (AC10)').toBe(false);
    expect(after[0].Is_Decision_Maker_Missing__c, 'closed deals carry no missing marker (AC10)').toBe(false);
    expect(after[0].Decision_Maker_Names__c, 'closed deals carry no names (AC10)').toBeFalsy();
  });
});

test.describe('[SCRUM-506] AC7/AC8 — the manager gap list (report)', () => {
  // The report frame (iframe lookup + lazy grid stabilisation) needs far more
  // than the 30 s default — house precedent: _probe502g uses 240 s, SCRUM-417
  // 660 s under org load. First run died AT 30 s while the grid was still loading.
  test.setTimeout(240000);
  test('AC7/AC8: Total = viewer-visible truth, amount groups descending, largest group first, Won/Lost excluded', async ({ page }) => {
    const truth = soql(
      `SELECT Id, Name, StageName, Amount FROM Opportunity WHERE Is_Decision_Maker_Missing__c = true AND IsClosed = false AND OwnerId = '${ME.id}'`
    );
    const allOrg = soqlCount(`SELECT COUNT() FROM Opportunity WHERE Is_Decision_Maker_Missing__c = true AND IsClosed = false`);
    const maxAmount = Math.max(...truth.map((r) => r.Amount));
    const maxCount = truth.filter((r) => r.Amount === maxAmount).length;
    console.log(`[AC7] viewer-visible=${truth.length}, org-wide Missing+open=${allOrg} (scope=team without a role = own deals — 505-precedent)`);

    const frame = await reportFrame(page);
    const grid = await readReport(frame);
    console.log(`[AC7] UI total=${grid.total}; groups=${JSON.stringify(grid.groups)}; rows=${grid.rows.length}; captions=${JSON.stringify(grid.headerRow)}`);

    expect(grid.total, `Report "Total Records ${grid.total}" != SOQL ${truth.length} viewer-visible Missing+open deals`).toBe(truth.length);
    expect(grid.rows.length > 0, 'no detail row rendered at all').toBe(true);

    // AC7 "largest first": the platform's own sort caption + the first group's count.
    // Measured wording (run 2026-12-05): "Sorted by Amount, largest-to-smallest" +
    // "Descending" — case-insensitive, either phrase proves the sort direction.
    const captions = grid.headerRow.filter((c: string) => c.length > 0);
    expect(captions.length, `caption row has ${captions.length} cells (${JSON.stringify(captions)}) — four expected (group + three detail columns)`).toBe(4);
    expect(captions[0].match(/largest-to-smallest|descending/i), `the amount group is not sorted largest-first (${captions[0]})`).toBeTruthy();
    expect(grid.groups.length > 0, 'no group header rendered').toBe(true);
    expect(grid.groups[0].count, `first group shows ${grid.groups[0].count} (${grid.groups[0].header}), org max-amount group has ${maxCount}`).toBe(maxCount);
    const groupSum = grid.groups.reduce((s, g) => s + g.count, 0);
    expect(groupSum, 'group counts must sum to the total').toBe(grid.total);

    // every rendered row sits in the viewer-visible truth set
    const truthNames = new Set(truth.map((r) => r.Name));
    for (const row of grid.rows) {
      expect(truthNames.has(row.name), `rendered row "${row.name}" is not a viewer-visible Missing+open deal`).toBe(true);
    }
    // AC10 on the list: no closed stage cell among the rendered rows
    const closedCells = grid.rows.filter((r) => r.stage === 'Closed Won' || r.stage === 'Closed Lost');
    expect(closedCells.length, `closed-stage rows rendered: ${JSON.stringify(closedCells.map((r) => r.name))}`).toBe(0);

    // detail columns: name, owner, stage (AMOUNT is the grouping, not a column)
    const detailCaptions = captions.slice(1).map((c: string) => c.toLowerCase());
    for (const probe of ['opportunity name', 'opportunity owner', 'stage']) {
      expect(detailCaptions.some((c: string) => c.startsWith(probe)), `detail column "${probe}" missing (${JSON.stringify(detailCaptions)})`).toBe(true);
    }
  });
});

test.describe('[SCRUM-506] AC9 — attribution invariant at the end state', () => {
  test('AC9: Has=true count equals DM-OCR-bearing deals; the Missing mechanism is alive', async () => {
    const hasTrue = soqlCount(`SELECT COUNT() FROM Opportunity WHERE Has_Decision_Maker__c = true`);
    const withDm = soqlCount(`SELECT COUNT() FROM Opportunity WHERE Id IN (SELECT OpportunityId FROM OpportunityContactRole WHERE Role = 'Decision Maker')`);
    expect(hasTrue, 'every Has=true must trace to a DM-OCR-bearing deal').toBe(withDm);
    const missing = soqlCount(`SELECT COUNT() FROM Opportunity WHERE Is_Decision_Maker_Missing__c = true`);
    expect(missing, 'live control: the Missing flag mechanism must still be firing (guards a zero-blind assertion)').toBeGreaterThan(0);
    console.log(`[AC9] Has=true=${hasTrue} == withDm=${withDm}; Missing=true=${missing} (control > 0)`);
  });
});