import { test } from '@playwright/test';
import { resolveOrg } from './org';
// SCRUM-502 probe b: accessible names of every control on the create entry point,
// plus the row links and counts on the cleanup list. Measurement only, no writes.
test('probe502b', async ({ page }) => {
  const origin = resolveOrg().lightningUrl;
  await page.goto(origin + '/lightning/cmp/c__customercreate', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(8000);
  console.log('=== create form controls ===');
  for (const inp of await page.locator('input').evaluateAll((es) => es.map(e => {
    const a = e.getAttribute('aria-label') || e.getAttribute('placeholder') || e.getAttribute('name') || '';
    return (e.getAttribute('type') || e.getAttribute('role') || '') + '|' + a + '|' + (e.getAttribute('readonly') || '');
  }))) console.log('  input ' + inp);
  for (const b of await page.locator('button, [role=button], [role=combobox]').evaluateAll((es) =>
    es.map(e => (e.getAttribute('role') || e.tagName) + '|' + (e.getAttribute('aria-label') || e.textContent || '').trim())))
    console.log('  control ' + b);
  const warns = await page.locator('[role=alert], .slds-modal_prompt, [role=dialog]').evaluateAll(es => es.length);
  console.log('  alertish_blocks=' + String(warns));
  const rows = await page.locator('a[href]').evaluateAll(es => es.map(e => e.textContent).filter(t => t && t.length > 2));
  console.log('  anchors=' + rows.length + ' names=' + rows.slice(0, 12).join(' / '));
  const dup = rows.filter(t => /United Oil|Oil & Gas|TEST-SCRUM/i.test(t));
  console.log('  business_or_fixture_rows=' + dup.join(' || '));

  console.log('=== cleanup list ===');
  await page.goto(origin + '/lightning/cmp/c__customerduplicates', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(8000);
  const body = await page.locator('body').innerText();
  console.log('  has_2000=' + String(body.includes('2000')) + ' has_50=' + String(body.includes('50')));
  const links = await page.locator('a[href]').evaluateAll(es => es.map(e => e.textContent));
  const biz = links.filter(t => /United Oil|Oil & Gas|Singapore|Gro'ers|Retail|Savill|Kingsoft|Tampa/i.test(t));
  console.log('  linkable_names=' + links.length + ' business_links=' + biz.join(' || '));
})
