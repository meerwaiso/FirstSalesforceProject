import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';
import { execSync } from 'child_process';
import { writeFileSync } from 'fs';

// Scratch probe (NOT part of the suite): what does the create page say AFTER the
// warned save landed? The wording is read from the live page, not remembered.
const ENTRY = '/lightning/cmp/c__customercreate';
const TRIO = ['United Oil & Gas Corp.', 'United Oil & Gas, UK', 'United Oil & Gas, Singapore'];
const R4 = 'TEST-SCRUM502-R4';
const CITY = 'Testcity';
const SHARED = 'http://www.uos.com';

function sweep(name: string) {
  for (const stale of sfQuery(`SELECT Id FROM Account WHERE Name='${name}'`)) {
    execSync(`sf data delete record --target-org Test-Org -s Account -i ${String(stale.Id)} --json`);
  }
}
function sfQuery(sql: string): any[] {
  const raw = execSync(`sf data query --target-org Test-Org -q "${sql}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.records;
}

test('[probe502g] post-save page text on the create path', async ({ page }) => {
  test.setTimeout(240000);
  await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  await page.getByRole('textbox', { name: 'Customer name' }).first().fill(R4);
  await page.getByRole('textbox', { name: 'City' }).first().fill(CITY);
  await page.getByRole('textbox', { name: 'Website' }).first().fill(SHARED);
  await page.waitForTimeout(12000);
  const before = await page.evaluate(() => document.body.innerText);
  await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
  await page.waitForTimeout(15000);
  const after = await page.evaluate(() => document.body.innerText);
  const url = String(page.url());
  const rows = sfQuery(`SELECT Id, Name FROM Account WHERE Name='${R4}'`);
  const i = after.indexOf('Dublett');
  writeFileSync('scratch/probe502g-dump.json', JSON.stringify({
    url,
    savedCount: rows.length,
    savedId: rows.length ? String(rows[0].Id) : '',
    beforeHasSaved: before.includes('Saved'),
    afterHasSavedWord: after.includes('Saved'),
    afterTail: after.slice(Math.max(0, i - 300), i + 700),
    afterButtons: await page.getByRole('button').evaluateAll((es) => es.map((e) => (e.textContent || '').trim())),
  }, null, 1));
  for (const m of TRIO) expect(before, 'probe: warning named every trio member before the save').toContain(m);
  expect(rows.length, 'probe: the warned save landed exactly one record').toBe(1);
  sweep(R4);
});
