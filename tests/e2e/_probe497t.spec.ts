import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe t (not a verdict): the cmp page fetched "auraCmpDef?_def=markup://c:customercreate"
// with 200, then Lightning toasted "Sorry to interrupt — CSS Error". Read the BODY of
// exactly that request — the org's own answer about the component definition.
test('[probe497t] cmp def body', async ({ page }) => {
  test.setTimeout(180000);
  const bodies: string[] = [];
  page.on('response', async (resp) => {
    try {
      const u = resp.url();
      if (u.includes('auraCmpDef') && u.includes('markup%3A%2F%2Fc%3Acustomercreate') || u.includes('markup://c:customercreate')) {
        try {
          const buf = await resp.body();
          const txt = buf ? buf.toString('utf8') : '';
          bodies.push('LEN ' + txt.length + ' :: ' + txt.slice(0, 1200));
        } catch (e: any) { bodies.push('BODY ERR ' + String(e.message).slice(0, 200)); }
      }
    } catch (e) {}
  });
  await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__customercreate',
    { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(15000);
  console.log('URL: ' + page.url());
  console.log('DEFS: ' + bodies.join(' ||| ').slice(0, 4000));
  expect(bodies.length > 0, 'probe t: the cmp def request must have been made').toBe(true);
});
