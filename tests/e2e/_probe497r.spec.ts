import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe r (not a verdict): the cmp body innerText was cut at 500 chars — nav eats more.
// Dump the FULL text plus any element whose tag mentions the component, and the
// Lightning toast/error region that explains an empty component slot.
test('[probe497r] cmp full body + component host', async ({ page }) => {
  test.setTimeout(150000);
  await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__customercreate',
    { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(12000);
  console.log('URL: ' + page.url() + ' | ' + (await page.title()));
  const info = await page.evaluate(() => {
    const full = document.body ? document.body.innerText : '';
    const hosts = [...document.body.querySelectorAll('*')].filter((e) => /customer/i.test(e.tagName));
    const toasts = [...document.body.querySelectorAll('[role="alert"], .toast, .slds-toast-body')].map((e) => (e.textContent || '').trim().slice(0, 200));
    return {
      fullLen: full.length,
      head: full.slice(0, 300),
      tail: full.slice(-700),
      hosts: hosts.map((e) => e.tagName + (e.shadowRoot ? '(shadow:' + ((e.shadowRoot.textContent || '').trim().length) + ')' : '(no shadow)')).slice(0, 20),
      toasts: toasts.slice(0, 8),
    };
  });
  console.log('FULL LEN: ' + info.fullLen + ' HEAD: ' + info.head.replace(/\s+/g, ' '));
  console.log('TAIL: ' + info.tail.replace(/\s+/g, ' '));
  console.log('HOSTS: ' + info.hosts.join(' ; '));
  console.log('TOASTS: ' + info.toasts.join(' | '));
  expect(info.hosts.length > 0, 'probe r: a component host element must exist on the cmp page').toBe(true);
});
