import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe u (not a verdict): control vs subject. cmp of a component that surely does
// NOT exist vs the two shipped ones — same toast/empty-page for the missing one means
// cmp serves nothing in this org (org-level); a different answer means our components
// were found and fail to render (component-level).
test('[probe497u] cmp control + subjects', async ({ page }) => {
  test.setTimeout(240000);
  const routes = ['/lightning/cmp/c__definitelymissing497', '/lightning/cmp/c__customerduplicates', '/lightning/cmp/c__customercreate'];
  const seen: string[] = [];
  for (const r of routes) {
    await page.goto(resolveOrg().lightningUrl + r, { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(8000);
    const info = await page.evaluate(() => {
      const full = document.body ? document.body.innerText.replace(/\s+/g, ' ') : '';
      const toasts: string[] = [];
      document.body.querySelectorAll('*').forEach((e) => {
        if (/toast|alert|error/i.test(e.className || '')) {
          const own = (e.textContent || '').trim();
          if (own && own.length < 400) toasts.push(own);
        }
      });
      const hosts = [...document.body.querySelectorAll('*')].filter((e) => /customer/i.test(e.tagName)).map((e) => e.tagName);
      return { len: full.length, toasts: toasts.slice(0, 6), hosts: hosts, title: document.title };
    });
    seen.push('ROUTE ' + r + ' title=' + info.title + ' bodyLen=' + info.len + ' hosts=' + info.hosts.join(',') + ' toasts=' + info.toasts.join(' ~ '));
  }
  console.log('SEEN: ' + seen.join(' || '));
  expect(seen.length === 3, 'probe u records; always true').toBe(true);
});
