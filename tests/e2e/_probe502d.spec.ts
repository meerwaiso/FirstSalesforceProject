import { test } from '@playwright/test';
import { resolveOrg } from './org';
// SCRUM-502 probe d: with the form filled, what are the warning row's elements —
// are the customer names anchors, and what does clicking one do? Fills the form,
// never saves, so nothing is written.
test('probe502d', async ({ page }) => {
  const origin = resolveOrg().lightningUrl;
  await page.goto(origin + '/lightning/cmp/c__customercreate', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  await page.getByRole('textbox', { name: 'Customer name' }).first().fill('TEST-SCRUM502-PROBE');
  await page.getByRole('textbox', { name: 'City' }).first().fill('Testcity');
  await page.getByRole('textbox', { name: 'Website' }).first().fill('http://www.uos.com');
  await page.waitForTimeout(12000);
  const anchors = await page.locator('a[href]').evaluateAll((es) => es.map((e) => {
    const r = e.getBoundingClientRect();
    return (e.textContent || '') + ' | href=' + (e.getAttribute('href') || '') + ' | role=' + (e.getAttribute('role') || '') + ' | y=' + Math.round(r.y);
  }));
  console.log('=== anchors on the filled create page ===');
  for (const a of anchors) console.log('  ' + a);
  const rows = await page.evaluate(() => {
    const out: string[] = [];
    const walk = (el: any, depth: any) => {
      if (depth > 6) return;
      for (const c of (el?.children ?? [])) {
        const t = (c.textContent || '').trim();
        if (/United Oil/.test(t) && t.length < 200) out.push(c.tagName + '[' + (c.getAttribute('role') || '') + ']' + (c.getAttribute('href') ? ' href=' + c.getAttribute('href') : '') + ' :: ' + t.slice(0, 160));
        walk(c, depth + 1);
      }
    };
    walk(document.body, 0);
    return out.slice(0, 12);
  });
  console.log('=== rows carrying a trio name ===');
  for (const r of rows) console.log('  ' + r);
})
