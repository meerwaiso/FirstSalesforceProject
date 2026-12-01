import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe p (not a verdict): which route serves the checked create entry point?
// Candidates measured so far: cmp bounced to the shell (probe o). Now: the AppPage
// route by FlexiPage Id (read back: New_Customer_checked = 0M0WU00000FJiKr0AL,
// Customer_Duplicate_Overview = 0M0WU00000FJfd70AD) and the cmp route with a
// longer wait + iframe frames (does cmp serve the component inside a frame?).
test('[probe497p] which route serves the entry point', async ({ page }) => {
  test.setTimeout(240000);
  const routes = [
    '/lightning/flexipage/0M0WU00000FJiKr0AL',
    '/lightning/flexipage/0M0WU00000FJfd70AD',
    '/lightning/cmp/c__customercreate',
  ];
  let anyHit = false;
  for (const r of routes) {
    await page.goto(resolveOrg().lightningUrl + r, { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(15000);
    console.log('ROUTE: ' + r + ' -> ' + page.url() + ' | ' + (await page.title()));
    const frames = page.frames();
    const frameUrls = frames.map((f) => f.url());
    console.log('FRAMES(' + frames.length + '): ' + frameUrls.join(' ; ').slice(0, 600));
    let hits = 0;
    for (const f of frames) {
      try {
        const btn = await f.getByRole('button', { name: /save customer anyway|open/i }).count();
        const tb = await f.getByRole('textbox', { name: /customer name/i }).count();
        if (btn + tb > 0) hits++;
      } catch (e) {}
    }
    console.log('FRAME HITS: ' + hits);
    if (hits > 0) anyHit = true;
  }
  expect(anyHit, 'probe p: at least one route must serve the entry point UI').toBe(true);
});
