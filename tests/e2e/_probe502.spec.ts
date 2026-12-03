import { test } from '@playwright/test';
import { resolveOrg } from './org';
// SCRUM-502 probe: what does the deployed create entry point render in Test-Org,
// and is the shipped route reaching the component at all? Measurement only.
test('probe502', async ({ page }) => {
  const origin = resolveOrg().lightningUrl;
  for (const route of ['/lightning/cmp/c__customercreate', '/lightning/cmp/c__customerduplicates']) {
    await page.goto(origin + route, { waitUntil: 'domcontentloaded', timeout: 90000 });
    try { await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 }); } catch {}
    await page.waitForTimeout(7000);
    console.log('### ' + route + ' -> ' + page.url());
    console.log('  title=' + (await page.title()));
    const body = await page.locator('body').innerText();
    const flat = body.replace(/\s+/g, ' ');
    console.log('  body_head=' + flat.slice(0, 400));
    for (const marker of ['Save customer anyway', 'Customer name', 'City', 'Website',
                          'Customers that probably belong together', '2000', 'Nothing is merged']) {
      console.log('  marker[' + marker + ']=' + (flat.includes(marker) ? 'yes' : 'NO'));
    }
  }
})
