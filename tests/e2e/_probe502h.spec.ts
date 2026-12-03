import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';
import { execSync } from 'child_process';
import { appendFileSync } from 'fs';

// Scratch probe (NOT part of the suite): reproduce the create path's post-save
// wording twice on one page — once for a warned (Rule B) candidate, once for a
// candidate nobody has — and read the org census after each click.
const ENTRY = '/lightning/cmp/c__customercreate';
const SHARED = 'http://www.uos.com';
const CITY = 'Testcity';

function sfQuery(sql: string): any[] {
  const raw = execSync(`sf data query --target-org Test-Org -q "${sql}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.records;
}
function sweep(name: string) {
  for (const stale of sfQuery(`SELECT Id FROM Account WHERE Name='${name}'`)) {
    execSync(`sf data delete record --target-org Test-Org -s Account -i ${String(stale.Id)} --json`);
  }
}

async function oneSave(page: any, name: string, site: string) {
  await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(9000);
  await page.getByRole('textbox', { name: 'Customer name' }).first().fill(name);
  await page.getByRole('textbox', { name: 'City' }).first().fill(CITY);
  await page.getByRole('textbox', { name: 'Website' }).first().fill(site);
  await page.waitForTimeout(11000);
  const before = await page.evaluate(() => document.body.innerText);
  await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
  await page.waitForTimeout(14000);
  const after = await page.evaluate(() => document.body.innerText);
  const rows = sfQuery(`SELECT Id, Name FROM Account WHERE Name='${name}'`);
  appendFileSync('scratch/probe502h-dump.jsonl', JSON.stringify({
    name, site,
    warningShown: before.includes('Probable duplicates found'),
    claimsSaved: after.includes('Saved:'),
    claimsFailed: after.includes('The customer could not be saved.'),
    orgRowsAfterSave: rows.length,
    orgId: rows.length ? String(rows[0].Id) : '',
  }) + '\n');
  return rows.length;
}

test('[probe502h] warned candidate and unmatched candidate: page wording vs org census', async ({ page }) => {
  test.setTimeout(300000);
  const warned = 'TEST-SCRUM502-HP-A';
  const unmatched = 'TEST-SCRUM502-HP-B';
  const aRows = await oneSave(page, warned, SHARED);
  const bRows = await oneSave(page, unmatched, 'hp-probe-502.de');
  // falsifiable: each of the two saves must be visible in the org exactly once
  expect(aRows, 'warned candidate: org census after the click').toBe(1);
  expect(bRows, 'unmatched candidate: org census after the click').toBe(1);
  sweep(warned);
  sweep(unmatched);
  expect(sfQuery(`SELECT Id FROM Account WHERE Name='${warned}'`).length +
    sfQuery(`SELECT Id FROM Account WHERE Name='${unmatched}'`).length, 'probe swept its own fixtures')
    .toBe(0);
});
