import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

/**
 * SCRUM-497 round-5 measurement (Architect: one real session as devo).
 * Not the spec — a probe that prints what the page actually shows:
 *  1. which placement renders the two Custom Links, and their labels
 *  2. the address bar after clicking each (the measured route)
 *  3. what each /lightning/c/... form opens
 */

const baseURL = resolveOrg().lightningUrl;
const REC = '/lightning/r/Account/001WU0000242xNLYAY/view'; // United Oil & Gas Corp.

test('[probe] placements, labels and the address bar after each click', async ({ page, browserName }) => {
  test.setTimeout(300000);
  expect(browserName).toBe('chromium');

  await page.goto(baseURL + REC, { waitUntil: 'domcontentloaded' });
  await page.waitForSelector('.slds-global-header', { timeout: 60000 });
  const more = page.getByRole('button', { name: /Show more actions/i }).first();
  if (await more.count() > 0) {
    await more.click();
    await page.waitForTimeout(3000);
  }

  // every anchor on the page: label -> href (one read, no cascade)
  const anchors = await page.locator('a').evaluateAll(async (els: any[]) => {
    const out: string[] = [];
    for (const el of els) {
      const text = ((await el.getAttribute('aria-label')) || el.textContent || '').replace(/\s+/g, ' ').trim();
      const href = (await el.getAttribute('href')) || '';
      if (text) out.push(text + ' -> ' + href);
    }
    return out;
  });
  const dup = anchors.filter((a) => /duplic|dublett|dublet/i.test(a));
  console.log('PROBE anchors=' + anchors.length + ' dup-ish=' + JSON.stringify(dup));

  const buttons = await page.locator('button').evaluateAll(async (els: any[]) => {
    const out: string[] = [];
    for (const el of els) {
      const n = ((await el.getAttribute('aria-label')) || el.textContent || '').replace(/\s+/g, ' ').trim();
      if (/duplic|dublett|dublet/i.test(n)) out.push(n);
    }
    return out;
  });
  console.log('PROBE dup buttons=' + JSON.stringify(buttons));

  // click the first duplicate-ish link/button and read the address bar
  const handle = page.getByRole('link', { name: /Open\s*(Duplicate|Kinder|Kunden|Dublett)/i }).first();
  if (await handle.count() > 0) {
    await handle.click();
    await page.waitForTimeout(6000);
    console.log('PROBE after click url=' + page.url + ' title=' + (await page.title()).replace(/\s+/g, ' '));
    const body = (await page.locator('body').innerText()).replace(/\s+/g, ' ').slice(0, 300);
    console.log('PROBE after click body=' + body);
  } else {
    console.log('PROBE no clickable duplicate-ish link on the record page');
  }

  // direct forms: what does each open?
  for (const route of ['/lightning/c/Customer_Duplicate_Overview',
                       '/lightning/c/New_Customer_checked',
                       '/lightning/app/' + 'Customer_Duplicate_Overview',
                       '/apex/' + 'CustomerDuplicateOverview']) {
    await page.goto(baseURL + route, { waitUntil: 'domcontentloaded' });
    await page.waitForTimeout(4000);
    const t = (await page.title()).replace(/\s+/g, ' ');
    const b = (await page.locator('body').innerText()).replace(/\s+/g, ' ').slice(0, 200);
    console.log('PROBE route=' + route + ' url=' + page.url + ' title=' + t + ' body=' + b);
  }
});
