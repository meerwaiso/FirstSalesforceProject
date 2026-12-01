import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe s (not a verdict): cmp renders an empty region with a 'Loading...' toast —
// capture the network round-trips of the cmp navigation to read the org's own
// answer (which request failed, and why).
test('[probe497s] cmp network answer', async ({ page }) => {
  test.setTimeout(180000);
  const net: string[] = [];
  page.on('response', (resp) => {
    try {
      const st = resp.status();
      const u = resp.url();
      if (st >= 400 || /cmp|component|customercreate/i.test(u)) {
        net.push('NET ' + st + ' ' + u.slice(0, 160));
      }
    } catch (e) {}
  });
  await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__customercreate',
    { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(15000);
  console.log('URL: ' + page.url() + ' | ' + (await page.title()));
  console.log('NET: ' + net.join(' | '));
  const toasts = await page.evaluate(() => {
    const out: string[] = [];
    document.body.querySelectorAll('*').forEach((e) => {
      if (/toast|alert|error/i.test(e.className || '') ) {
        const own = (e.textContent || '').trim();
        if (own) out.push(own.slice(0, 300));
      }
    });
    return out.slice(0, 12);
  });
  console.log('TOASTS: ' + JSON.stringify(toasts));
  expect(toasts.length >= 0, 'probe s just records; no assertion').toBe(true);
});
