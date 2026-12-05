import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';
import { execSync } from 'child_process';
import { readFileSync, existsSync } from 'fs';

/**
 * SCRUM-503 — the shipped create path must report a save that actually saved.
 *
 * Defect (Tester-Agent, 2026-12-03, head bc3490e): `customercreate.js` tested
 * `res.created === true` while `AccountDuplicateController.createRecord` puts the
 * key `saved`. The page therefore printed "The customer could not be saved." on
 * EVERY save, including the ones that landed. Fix at head 58e5982 (reader side,
 * Architect decision SCRUM-503 comment 24253): `res.saved === true`, and the dead
 * `res.firstError` read dropped.
 *
 * This spec is the falsifiable guard for that fix. It would have been RED at
 * bc3490e: the failure wording is asserted absent, and the success wording and
 * the saved record's name are asserted present, on both save routes.
 *
 * Fixture policy: everything written here is named TEST-SCRUM503-* and swept at
 * the end of each test. The business trio (uos.com) is read, never written.
 * Never overlapping a SCRUM-497 / SCRUM-502 run: those sweep TEST-SCRUM502-*.
 */

const ENTRY = '/lightning/cmp/c__customercreate';
const TRIO_SITE = 'http://www.uos.com';   // existing business trio -> Rule B warns
const CITY = 'Testcity';

const WARNED = 'TEST-SCRUM503-WARNED';    // saved although a duplicate was warned
const SOLO = 'TEST-SCRUM503-SOLO';        // saved with no duplicate at all
const SOLO_SITE = 'solo-site-503.de';

const FAILURE_WORDING = /could not be saved/i;

function sfQuery(sql: string): any[] {
  const raw = execSync(`sf data query --target-org Test-Org -q "${sql}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.records;
}
function sfCount(sql: string): number {
  const raw = execSync(`sf data query --target-org Test-Org -q "${sql}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.totalSize;
}
function sweep(name: string) {
  for (const stale of sfQuery(`SELECT Id FROM Account WHERE Name='${name}'`)) {
    execSync(`sf data delete record --target-org Test-Org -s Account -i ${String(stale.Id)} --json`);
  }
}

/** Open the shipped create entry point and prove it opened (its own button label). */
async function openCreate(page: any) {
  await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  const opened = await page.evaluate(() => document.body.innerText);
  expect(opened, 'the create entry point opened').toContain('Save customer anyway');
}

async function fill(page: any, name: string, website: string) {
  await page.getByRole('textbox', { name: 'Customer name' }).first().fill(name);
  await page.getByRole('textbox', { name: 'City' }).first().fill(CITY);
  await page.getByRole('textbox', { name: 'Website' }).first().fill(website);
}

/**
 * The three-part contract of SCRUM-503, read from the page text AFTER the save:
 * the success wording is there, it names the record that landed, and the failure
 * wording from the defect is gone. Asserted on a dump, never from recall.
 */
function assertSaveConfirmed(body: string, name: string, route: string) {
  expect(body, `${route}: the page reports a saved customer ('Saved:')`).toContain('Saved:');
  expect(body, `${route}: the confirmation names the record that landed (${name})`).toContain(name);
  expect(FAILURE_WORDING.test(body),
    `${route}: the defect wording "could not be saved" must NOT appear on a save that landed`).toBe(false);
}

test('[SCRUM-503 warned save] a save that warned still confirms the saved customer', async ({ page }) => {
  test.setTimeout(240000);
  await openCreate(page);
  await fill(page, WARNED, TRIO_SITE);
  await page.waitForTimeout(10000);
  const listed = await page.evaluate(() => document.body.innerText);
  expect(listed, 'precondition: the Website rule warns before the save').toContain('Probable duplicates found');
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${WARNED}'`),
    'precondition: nothing is stored before the save').toBe(0);

  await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
  await page.waitForTimeout(12000);
  const body = await page.evaluate(() => document.body.innerText);
  assertSaveConfirmed(body, WARNED, 'warned save');
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${WARNED}'`),
    'exactly one record after the warned save').toBe(1);
  sweep(WARNED);
});

test('[SCRUM-503 silent save] a save with no duplicate confirms the saved customer', async ({ page }) => {
  test.setTimeout(240000);
  await openCreate(page);
  await fill(page, SOLO, SOLO_SITE);
  await page.waitForTimeout(10000);
  const listed = await page.evaluate(() => document.body.innerText);
  expect(listed, 'precondition: a candidate nobody has stays silent').toContain('No probable duplicate found');

  await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
  await page.waitForTimeout(12000);
  const body = await page.evaluate(() => document.body.innerText);
  assertSaveConfirmed(body, SOLO, 'silent save');
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${SOLO}'`),
    'exactly one record after the silent save').toBe(1);
  sweep(SOLO);
});

test('[SCRUM-503 contract] the deployed bundle reads the key the controller puts', async ({ page }) => {
  // The fix is a key contract between the Apex Map and the JS reader. Both sides are read
  // from the ORG, not from the branch, so this test fails if the bundle deployed to Test-Org
  // is older than the fix. The retrieve lands in scratch/ (git-ignored) and never touches
  // the working tree.
  test.setTimeout(240000);
  await openCreate(page);   // proves the session is on the org's own Lightning host
  const outDir = 'scratch/org-bundle-503';
  execSync(`rm -rf ${outDir} && mkdir -p ${outDir}`, { stdio: 'pipe' });
  const raw = execSync(`sf project retrieve start --target-org Test-Org ` +
    `-m "LightningComponentBundle:customercreate" --output-dir ${outDir} --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'], maxBuffer: 64 * 1024 * 1024 });
  const clean = raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '');
  const json = JSON.parse(clean.slice(clean.indexOf('{')));
  expect(json.result.success, 'the org serves the customercreate bundle').toBe(true);
  // verified layout: `--output-dir X` puts the bundle at X/lwc/<name>/<name>.js, NOT under
  // X/force-app/main/default (measured 2026-12-05, scratch/org-bundle-503).
  const jsPath = `${outDir}/lwc/customercreate/customercreate.js`;
  expect(existsSync(jsPath), `the retrieved bundle carries customercreate.js at ${jsPath}`).toBe(true);
  const js = readFileSync(jsPath, 'utf-8');
  expect(js, 'the DEPLOYED reader tests res.saved — the key the controller puts').toContain('res.saved === true');
  // Code, not prose: the word "firstError" legitimately survives in the comment that records
  // WHY the dead read was dropped (measured 2026-12-05: a bare not.toContain('firstError') went
  // red on that comment while the deployed code was correct). Assert the reads, not the word.
  expect(js, 'the DEPLOYED reader makes no res.firstError read').not.toContain('res.firstError');
  expect(js, 'the DEPLOYED reader makes no res.created read — the key that never existed').not.toContain('res.created');
  // and the Apex side really puts that key, read from the branch under test
  const apex = readFileSync('force-app/main/default/classes/AccountDuplicateController.cls', 'utf-8');
  expect(apex, 'the controller puts the key the reader now tests').toMatch(/put\('saved'/);
});