import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

/**
 * SCRUM-497 probe k: which panel shows the two Custom Links for devo,
 * by name of the surrounding heading, plus the full button list.
 * No filtering by guess — everything visible is printed.
 */

const REC = resolveOrg().lightningUrl + '/lightning/r/Account/001WU0000242xNLYAY/view';

test('[probe k] panels and every visible action on the Account record page', async ({ page, browserName }) => {
  test.setTimeout(300000);
  expect(browserName).toBe('chromium');

  await page.goto(REC, { waitUntil: 'domcontentloaded' });
  await page.waitForSelector('.slds-global-header', { timeout: 60000 });
  await page.waitForTimeout(6000);

  // open the Details tab the house way: it is a link in the tab header
  const tabLink = page.locator('a.tabHeader, .slds-tabHeader, [role=tab]').first();
  if (await tabLink.count() > 0) {
    console.log('PROBE tabheader count=' + await page.locator('a.tabHeader, .slds-tabHeader, [role=tab]').count() + ' first=' + (await tabLink.innerText()).replace(/\s+/g, ' '));
    await tabLink.click();
    await page.waitForTimeout(5000);
  } else {
    console.log('PROBE no tab header element on this page');
  }

  // every heading on the page, so each later finding can be attributed
  const heads = await Promise.race([page.ariaSnapshot(), (async () => {
    await page.waitForTimeout(20000);
    return 'TIMED_OUT_20s';
  })()]);
  const lines = String(heads).split('\n');
  console.log('PROBE snapshotLines=' + lines.length);
  console.log('PROBE headings=' + JSON.stringify(lines.filter((l: string) => /heading/.test(l)).slice(0, 30)));
  console.log('PROBE actionContext=' + JSON.stringify(lines.filter((l: string) => /action|duplic|dublett|weblink/i.test(l)).slice(0, 25)));

  const all = await page.locator('a, button, .slds-button, [role=button], span.slds-icon-wait-company-tab').evaluateAll(async (els: any[]) => {
    const out: string[] = [];
    for (const el of els) {
      const t = ((await el.getAttribute('aria-label')) || el.textContent || '').replace(/\s+/g, ' ').trim();
      const h = (await el.getAttribute('href')) || '';
      if (t) out.push(t + (h ? ' -> ' + h : ''));
    }
    return out;
  });
  console.log('PROBE allInteractive=' + JSON.stringify([...new Set(all)].slice(0, 80)));
});
