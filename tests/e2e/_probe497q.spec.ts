import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe q (not a verdict): cmp on the .my.salesforce.com instanceUrl (not the
// lightning.force.com domain) — the session was minted for Lightning, does the
// component render there at all? Also dump what the cmp body holds verbatim.
test('[probe497q] cmp on instanceUrl domain', async ({ page }) => {
  test.setTimeout(180000);
  const org = resolveOrg();
  const variants = [org.instanceUrl + '/lightning/cmp/c__customercreate', org.lightningUrl + '/lightning/cmp/c__customercreate'];
  let anyHit = false;
  for (const u of variants) {
    const resp = await page.goto(u, { waitUntil: 'domcontentloaded', timeout: 90000 });
    console.log('STATUS: ' + (resp ? resp.status() + ' ' + resp.url() : '?'));
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(12000);
    console.log('URL: ' + page.url() + ' | ' + (await page.title()));
    for (const f of page.frames()) {
      const t = await f.evaluate(() => document.body ? document.body.innerText.replace(/\s+/g, ' ').slice(0, 500) : '');
      const btn = await f.getByRole('button', { name: /save|save customer/i }).count();
      const anyBtn = await f.getByRole('button').count();
      const links = await f.getByRole('link').count();
      console.log('FRAME text: ' + t + ' | button=' + btn + ' buttons=' + anyBtn + ' links=' + links);
      if (btn > 0 || t.includes('Neue Kunden')) anyHit = true;
    }
  }
  expect(anyHit, 'probe q: cmp must render the component on at least one domain').toBe(true);
});
