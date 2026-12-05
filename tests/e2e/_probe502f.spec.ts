import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';
import { writeFileSync } from 'fs';

// Scratch probe (NOT part of the suite): dump the create page's warning DOM
// once the Website-rule candidate is typed, so locators/wordings are read
// from the live page rather than guessed.
const ENTRY = '/lightning/cmp/c__customercreate';
const TRIO = ['United Oil & Gas Corp.', 'United Oil & Gas, UK', 'United Oil & Gas, Singapore'];

test('[probe502f] dump anchors and warning text on the create page', async ({ page }) => {
  await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);

  await page.getByRole('textbox', { name: 'Customer name' }).first().fill('TEST-SCRUM502-R4');
  await page.getByRole('textbox', { name: 'City' }).first().fill('Testcity');
  await page.getByRole('textbox', { name: 'Website' }).first().fill('http://www.uos.com');
  await page.waitForTimeout(12000);

  const body = await page.evaluate(() => document.body.innerText);
  const anchors = await page.locator('a[href]').evaluateAll((es) => es.map((e) => ({
    t: (e.textContent || '').trim(), href: e.getAttribute('href') || ''
  })));
  writeFileSync('scratch/probe502f-dump.json', JSON.stringify({
    anchors,
    text: body.slice(Math.max(0, body.indexOf('Probable') - 200), body.indexOf('Probable') + 900),
    buttons: await page.getByRole('button').evaluateAll((es) => es.map((e) => (e.textContent || '').trim())),
  }, null, 1));
  expect(body, 'probe only: page opened').toContain('Save customer anyway');
});
