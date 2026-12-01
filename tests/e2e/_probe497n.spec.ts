import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

/**
 * SCRUM-497 probe n: the two Custom Links render as menuitems in the
 * Global Actions dropdown (measured in _probe497l.spec.ts). Click each and
 * name the page that opens: address bar + title + first body lines.
 */

const REC = resolveOrg().lightningUrl + '/lightning/r/Account/001WU0000242xNLYAY/view';
const LABELS = ['Open Duplicate-Check Page', 'Open Kunden-Dublettes-Uebersicht'];

test('[probe n] click each Custom Link and name the page that opened', async ({ page, browserName }) => {
  test.setTimeout(420000);
  expect(browserName).toBe('chromium');

  await page.goto(REC, { waitUntil: 'domcontentloaded' });
  await page.waitForSelector('.slds-global-header', { timeout: 60000 });
  await page.waitForTimeout(5000);

  const more = page.getByRole('button', { name: 'Show more actions' }).first();
  await more.click();
  await page.waitForTimeout(4000);

  for (const label of LABELS) {
    const item = page.getByRole('menuitem', { name: label, exact: true }).first();
    const n = await item.count();
    if (n === 0) {
      console.log('PROBE label not found: ' + label);
      continue;
    }
    await item.click();
    await page.waitForTimeout(8000);
    const t = (await page.title()).replace(/\s+/g, ' ');
    const b = (await page.locator('body').innerText()).replace(/\s+/g, ' ').slice(0, 300);
    console.log('PROBE clicked=' + label + ' url=' + page.url() + ' title=' + t + ' body=' + b);
    // go back to the record page for the next click
    await page.goto(REC, { waitUntil: 'domcontentloaded' });
    await page.waitForTimeout(5000);
    const more2 = page.getByRole('button', { name: 'Show more actions' }).first();
    if (await more2.count() > 0) {
      await more2.click();
      await page.waitForTimeout(3000);
    }
  }
});
