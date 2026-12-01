import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe v (not a verdict): cmp/c__customercreate reports a failed Aura action
// ("aura.Component.reportFailedAction"). Read THAT request's POST body — the org's
// own error text for our component, and compare with the working duplicates cmp.
test('[probe497v] reportFailedAction body', async ({ page }) => {
  test.setTimeout(240000);
  let current = '';
  const posts: string[] = [];
  const listener = async (resp: any) => {
    try {
      if (/reportFailedAction/i.test(resp.url())) {
        try {
          const pd = await resp.requestPostData();
          posts.push(current + ' :: ' + (pd && pd.postData ? String(pd.postData).slice(0, 1500) : 'no post data'));
        } catch (e: any) { posts.push(current + ' :: ERR ' + String(e.message).slice(0, 120)); }
      }
    } catch (e: any) {}
  };
  page.on('response', listener);
  for (const comp of ['customercreate', 'customerduplicates']) {
    current = comp;
    await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__' + comp, { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForTimeout(9000);
  }
  console.log('FAILED-ACTION POSTS: ' + posts.join(' ||| ').slice(0, 3000));
  expect(true, 'probe v records').toBe(true);
});
