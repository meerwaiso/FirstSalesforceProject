import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe o (not a verdict): what does /lightning/cmp/c__customercreate hold — light DOM
// innerText vs open shadow DOM text, and which Playwright locators pierce the component?
test('[probe497o] cmp page structure', async ({ page }) => {
  test.setTimeout(120000);
  await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__customercreate',
    { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  console.log('URL: ' + page.url());
  console.log('TITLE: ' + (await page.title()));

  const struct = await page.evaluate(() => {
    const shadowHosts: string[] = [];
    let shadowText = '';
    document.body.querySelectorAll('*').forEach((e) => {
      const sr = e.shadowRoot;
      if (sr) {
        try {
          const t = sr.textContent || '';
          if (t && t.trim().length > 5) { shadowHosts.push(e.tagName); shadowText += ' ' + t; }
        } catch (err) {}
      }
    });
    return { bodyInner: document.body.innerText.slice(0, 400), shadowHosts: shadowHosts.slice(0, 40), shadowText: shadowText.slice(0, 600) };
  });
  console.log('LIGHT: ' + struct.bodyInner.replace(/\s+/g, ' '));
  console.log('SHADOW HOSTS: ' + struct.shadowHosts.join(','));
  console.log('SHADOW TEXT: ' + struct.shadowText.replace(/\s+/g, ' '));

  const btn = await page.getByRole('button', { name: /save customer anyway/i }).count();
  const tb = await page.getByRole('textbox', { name: /customer name/i }).count();
  console.log('LOCATORS: button=' + btn + ' textbox=' + tb);
  expect(btn + tb > 0, 'probe: locators must see the component').toBe(true);
});
