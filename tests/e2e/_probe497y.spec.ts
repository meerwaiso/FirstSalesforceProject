import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe y (not a verdict): the cmp def for c__customercreate is delivered fully compiled,
// but the host element is never created — read the browser console during the cmp
// navigation: LWC logs the instantiation error there.
test('[probe497y] cmp console', async ({ page }) => {
  test.setTimeout(150000);
  const logs: string[] = [];
  page.on('console', (msg) => {
    try {
      const m = msg.text();
      if (/customercreate|component|error|Error|exception|fail/i.test(m)) logs.push(msg.type() + ': ' + m.slice(0, 300));
    } catch (e: any) {}
  });
  await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__customercreate', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(12000);
  console.log('CONSOLE: ' + logs.slice(0, 25).join(' ||| ').slice(0, 4000));
  expect(true, 'probe y records').toBe(true);
});
