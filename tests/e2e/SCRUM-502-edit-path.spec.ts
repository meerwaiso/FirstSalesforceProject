import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';
import { execSync } from 'child_process';
import { appendFileSync } from 'fs';

/**
 * SCRUM-502 — "the same per-rule check applies to the new value": a colleague
 * edits the Website of an existing customer on its object home to a value that
 * another customer already has, and the check must then flag the new pair.
 * Tester-authored E2E, Test-Org only; the fixture pair is TEST-SCRUM502-* and
 * swept at the end. The business trio is never touched.
 *
 * Measured 2026-12-03 (_probe502c.spec.ts): the object home's inline editor is
 * served at /lightning/r/Account/<Id>/edit (title "Edit <name> | Salesforce"),
 * with a textbox labelled 'Website' and a button labelled 'Save'.
 */

const ENTRY = '/lightning/cmp/c__customercreate';
const CLEANUP = '/lightning/cmp/c__customerduplicates';
const X_NAME = 'TEST-SCRUM502-EDIT-X';
const Y_NAME = 'TEST-SCRUM502-EDIT-Y';
const START_SITE = 'start-site-502x.de';
const NEW_SITE = 'new-site-502y.de';   // Y already carries this Website
const CITY = 'Testcity';

function sfQuery(sql: string): any[] {
  const raw = execSync(`sf data query --target-org Test-Org -q "${sql}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.records;
}
function sfCount(sql: string): number {
  return sfQuery(sql.replace('COUNT()', 'Id')).length;
}
function parseFixturePairs(body: string): number {
  const m = body.match(/(\d+) pairs belong to the fixture families/);
  return m ? Number(m[1]) : 0;
}
function sweep(name: string) {
  for (const stale of sfQuery(`SELECT Id FROM Account WHERE Name='${name}'`)) {
    execSync(`sf data delete record --target-org Test-Org -s Account -i ${String(stale.Id)} --json`);
  }
}

test('[AC new value on the object home] editing the Website to a taken value flags the new pair', async ({ page }) => {
  test.setTimeout(300000);
  const origin = resolveOrg().lightningUrl;

  // Seed: two customers, Y already owns NEW_SITE, X owns START_SITE — no pair yet.
  for (const [name, site] of [[Y_NAME, NEW_SITE], [X_NAME, START_SITE]]) {
    await page.goto(origin + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(10000);
    await page.getByRole('textbox', { name: 'Customer name' }).first().fill(name);
    await page.getByRole('textbox', { name: 'City' }).first().fill(CITY);
    await page.getByRole('textbox', { name: 'Website' }).first().fill(site);
    await page.waitForTimeout(8000);
    await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
    await page.waitForTimeout(10000);
    expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${name}'`), `seed ${name} saved`).toBe(1);
  }
  const xId = String(sfQuery(`SELECT Id FROM Account WHERE Name='${X_NAME}'`)[0].Id);
  const yId = String(sfQuery(`SELECT Id FROM Account WHERE Name='${Y_NAME}'`)[0].Id);

  // BEFORE the edit: the cleanup list does not name this pair.
  await page.goto(origin + CLEANUP, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(12000);
  const beforeBody = await page.evaluate(() => document.body.innerText);
  expect(!beforeBody.includes(X_NAME), 'before the edit: X is not listed as a row').toBe(true);
  const beforeFixtures = parseFixturePairs(beforeBody);

  // The edit on the object home: Website -> a value Y already has, saved by the platform.
  await page.goto(origin + '/lightning/r/Account/' + xId + '/edit', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  expect(String(await page.title()), 'the inline editor of that customer opened').toContain('Edit');
  await page.getByRole('textbox', { name: 'Website' }).first().fill(NEW_SITE);
  await page.waitForTimeout(4000);
  // measurement (not an assertion): what the inline editor itself says about the new value
  const editBody = await page.evaluate(() => document.body.innerText);
  appendFileSync('scratch/editpath-dump.txt', JSON.stringify({
    editText: editBody.slice(0, 1200), namesY: editBody.includes(Y_NAME),
  }) + '\n');
  await page.getByRole('button', { name: 'Save' }).first().click();
  await page.waitForTimeout(12000);
  const editAfterSave = await page.evaluate(() => document.body.innerText);
  appendFileSync('scratch/editpath-dump.txt', JSON.stringify({
    postSaveListsY: editAfterSave.includes(Y_NAME),
    postSaveDuplicateWord: /probable duplicate|Dublett|duplicate customer/i.test(editAfterSave),
  }) + '\n');

  // The new value landed.
  const after = sfQuery(`SELECT Id, Website FROM Account WHERE Name='${X_NAME}'`)[0];
  expect(String(after.Website), 'the edited Website is stored').toBe(NEW_SITE);

  // AFTER the edit: the same per-rule check flags the new pair — cleanup list names both.
  await page.goto(origin + CLEANUP, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(15000);
  const afterBody = await page.evaluate(() => document.body.innerText);
  // fixture pairs are counted in words, never listed as rows (SCRUM-497 AC13) — so the
  // falsifiable measure of "the check ran on the new value" is that fixture-pair count.
  const afterFixtures = parseFixturePairs(afterBody);
  expect(afterFixtures, 'after the edit: the new X-Y pair is counted by the cleanup engine')
    .toBeGreaterThan(beforeFixtures);
  appendFileSync('scratch/editpath-dump.txt', JSON.stringify({
    beforeFixtures, afterFixtures,
    beforeListsX: beforeBody.includes(X_NAME), afterListsX: afterBody.includes(X_NAME),
  }) + '\n');

  // Housekeeping: fixtures are mine to delete — children before parents does not apply here.
  sweep(X_NAME);
  sweep(Y_NAME);
  const left = sfCount(`SELECT COUNT() FROM Account WHERE Name='${X_NAME}'`) + sfCount(`SELECT COUNT() FROM Account WHERE Name='${Y_NAME}'`);
  expect(left, 'the sweep leaves no fixture behind').toBe(0);
});
