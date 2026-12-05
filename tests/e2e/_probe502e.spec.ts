import { test } from '@playwright/test';
import { resolveOrg } from './org';
// SCRUM-502 probe e: the EXACT wording the create page prints around the warning
// rows and around a non-matching candidate — so the spec can assert real text.
test('probe502e', async ({ page }) => {
  test.setTimeout(160000);
  const origin = resolveOrg().lightningUrl;
  for (const [name, site] of [['TEST-SCRUM502-PROBE', 'http://www.uos.com'],
                              ['ZZ-SCRUM502-PROBE-NONE', 'nobody-has-this-502.de']]) {
    await page.goto(origin + '/lightning/cmp/c__customercreate', { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(10000);
    await page.getByRole('textbox', { name: 'Customer name' }).first().fill(name);
    await page.getByRole('textbox', { name: 'City' }).first().fill('Testcity');
    await page.getByRole('textbox', { name: 'Website' }).first().fill(site);
    await page.waitForTimeout(12000);
    const body = await page.evaluate(() => document.body.innerText);
    console.log('### candidate=' + name);
    console.log('  probable_hits=' + (body.match(/robable duplicate/gi) || []).length);
    const i = body.indexOf('United Oil');
    if (i >= 0) console.log('  around_rows=' + body.slice(Math.max(0, i - 240), i + 140).replace(/\s+/g, ' '));
    const j = body.search(/no probable|nothing prob|no duplicate|No Wahrschein/i);
    if (j >= 0) console.log('  negative_text=' + body.slice(j, j + 200).replace(/\s+/g, ' '));
    for (const w of ['Probable duplicates found', 'Wahrscheinliche Dublettes', 'No probable duplicate found', 'Save customer anyway']) {
      console.log('  has[' + w + ']=' + (body.includes(w) ? 'yes' : 'NO'));
    }
    const anchors = await page.locator('a[href]').evaluateAll((es) => es.map((e) => (e.textContent || '').trim()));
    console.log('  trio_anchors=' + anchors.filter((t) => /United Oil/.test(t)).join(' || '));
  }
})
