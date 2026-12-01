import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

/**
 * SCRUM-497 round-5 probe j: panel attribution + real AppPage routes.
 * Prints: tab names, every button/link after the Details tab is opened,
 * every button after the Actions tab is opened, and address bars.
 */

const REC = resolveOrg().lightningUrl + '/lightning/r/Account/001WU0000242xNLYAY/view';

function dump(page: any, tag: string) {
  return (async () => {
    const links = await page.locator('a').evaluateAll(async (els: any[]) => {
      const out: string[] = [];
      for (const el of els) {
        const t = ((await el.getAttribute('aria-label')) || el.textContent || '').replace(/\s+/g, ' ').trim();
        const h = (await el.getAttribute('href')) || '';
        if (t && /duplic|dublett|check/i.test(t)) out.push(t + ' -> ' + h);
      }
      return out;
    });
    const btns = await page.locator('button, [rolebutton], .slds-button').evaluateAll(async (els: any[]) => {
      const out: string[] = [];
      for (const el of els) {
        const t = ((await el.getAttribute('aria-label')) || el.textContent || '').replace(/\s+/g, ' ').trim();
        if (t && /duplic|dublett|check/i.test(t)) out.push(t);
      }
      return out;
    });
    console.log('PROBE ' + tag + ' dupLinks=' + JSON.stringify(links) + ' dupButtons=' + JSON.stringify(btns));
    return { links, btns };
  })();
}

test('[probe j] which panel renders the two links, and what each route opens', async ({ page, browserName }) => {
  test.setTimeout(360000);
  expect(browserName).toBe('chromium');

  await page.goto(REC, { waitUntil: 'domcontentloaded' });
  await page.waitForSelector('.slds-global-header', { timeout: 60000 });

  const tabs = await page.locator('[role=tabHeader], .slds-tabHeader, a.tabHeader, li').evaluateAll(async (els: any[]) => {
    const out: string[] = [];
    for (const el of els) {
      const t = (el.textContent || '').replace(/\s+/g, ' ').trim();
      if (t && t.length < 30) out.push(t);
    }
    return [...new Set(out)];
  });
  console.log('PROBE tabs=' + JSON.stringify(tabs.slice(0, 40)));

  await dump(page, 'on-landing-tab');

  for (const tabName of ['Details', 'Actions', 'Related']) {
    const tab = page.getByRole('tab', { name: tabName }).first();
    if (await tab.count() > 0) {
      await tab.click();
      await page.waitForTimeout(4000);
      await dump(page, 'after-' + tabName.toLowerCase() + '-tab-click');
    } else {
      console.log('PROBE no tab named ' + tabName);
    }
  }

  // the AppPage routes that the AppPage's own apexName implies
  for (const route of ['/apex/Customer_Duplicate_Overview', '/apex/New_Customer_checked',
                       '/lightning/r/__Customer_Duplicate_Overview__a/view']) {
    await page.goto(resolveOrg().lightningUrl + route, { waitUntil: 'domcontentloaded' });
    await page.waitForTimeout(5000);
    console.log('PROBE route=' + route + ' url=' + page.url() + ' title=' + (await page.title()).replace(/\s+/g, ' '));
    const b = (await page.locator('body').innerText()).replace(/\s+/g, ' ').slice(0, 220);
    console.log('PROBE route body=' + b);
  }
});
