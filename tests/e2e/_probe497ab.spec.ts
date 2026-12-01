import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe 497 ab (not a verdict): ALL same-origin POST bodies during cmp/c__customercreate
// (probe w filtered on reportFailedAction only — this names every endpoint the page posts
// to, with bodies). The failure reason of the component must be reported somewhere.
test('[probe497ab] all POSTs on cmp create route', async ({ page }) => {
  test.setTimeout(240000);
  const posts: string[] = [];
  page.on('request', (req) => {
    try {
      const u = typeof req.url === 'function' ? String(req.url()) : String(req.url);
      if (u.includes('salesforce.com')) {
        let pd = '';
        try { pd = String((typeof req.postData === 'function' ? req.postData() : req.postData) || ''); } catch (e: any) { pd = 'postdata-err'; }
        if (pd) {
          posts.push(u.slice(-80) + ' :: ' + pd.slice(0, 400));
        }
      }
    } catch (e: any) {}
  });
  await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__customercreate', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(12000);
  console.log('POSTCOUNT ' + posts.length);
  for (const p of posts) {
    console.log(p.slice(0, 420));
  }
  expect(true, 'probe ab records').toBe(true);
});
