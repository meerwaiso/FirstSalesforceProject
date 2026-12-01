import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

/**
 * SCRUM-497 probe m: the AppPage routes by FlexiPage Id, plus what each opens.
 * Ids read from the org (FlexiPage 0M0WU00000FJfd70AD = Customer_Duplicate_Overview,
 * 0M0WU00000FJiKr0AL = New_Customer_checked).
 */

const OVERVIEW_ID = '0M0WU00000FJfd70AD';
const CHECKED_ID = '0M0WU00000FJiKr0AL';

test('[probe m] AppPage route by Id and the page it opens', async ({ page, browserName }) => {
  test.setTimeout(300000);
  expect(browserName).toBe('chromium');

  for (const route of ['/lightning/app/' + OVERVIEW_ID,
                       '/lightning/app/' + CHECKED_ID,
                       '/' + OVERVIEW_ID,
                       '/lightning/a0/' + OVERVIEW_ID]) {
    await page.goto(resolveOrg().lightningUrl + route, { waitUntil: 'domcontentloaded' });
    await page.waitForTimeout(5000);
    const t = (await page.title()).replace(/\s+/g, ' ');
    const b = (await page.locator('body').innerText()).replace(/\s+/g, ' ').slice(0, 260);
    console.log('PROBE route=' + route + ' url=' + page.url() + ' title=' + t + ' body=' + b);
  }
});
