import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe 497 ac (not a verdict): response-event view — for ANY same-origin response whose
// url mentions component/report/error, print url + the REQUEST's postData (accessed as
// property chain, every form try-guarded). The org's failure report must be somewhere.
test('[probe497ac] component failure report via response event', async ({ page }) => {
  test.setTimeout(240000);
  const seen: string[] = [];
  page.on('response', (resp: { url: string }) => {
    try {
      const u = typeof resp.url === 'function' ? String(resp.url()) : String(resp.url);
      if (/reportFailedAction|component|error|interact/i.test(u)) {
        let pd = 'n/a';
        try {
          const rq = resp.request;
          if (rq) {
            const pdv = typeof rq.postData === 'function' ? rq.postData() : rq.postData;
            pd = String(pdv || '');
          }
        } catch (e2: any) { pd = 'ERR ' + String((e2 as { message?: string }).message || '?'); }
        seen.push(u.slice(-100) + ' [' + resp.status + '] PD: ' + pd.slice(0, 500));
      }
    } catch (e: any) {}
  });
  await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__customercreate', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(12000);
  console.log('SEEN2 ' + seen.length);
  for (const s of seen) {
    console.log(s.slice(0, 560));
  }
  expect(true, 'probe ac records').toBe(true);
});
