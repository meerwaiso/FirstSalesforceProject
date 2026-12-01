import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe w (not a verdict): same as probe v but with the right event — the request
// event carries postData directly. Capture the reportFailedAction POST bodies for
// both cmp components.
test('[probe497w] reportFailedAction postData', async ({ page }) => {
  test.setTimeout(240000);
  let current = '';
  const posts: string[] = [];
  page.on('request', (req) => {
    try {
      if (/reportFailedAction/i.test(req.url)) {
        let pd = '';
        try { pd = String(req.postData || ''); } catch (e: any) { pd = 'postdata-err'; }
        posts.push(current + ' :: ' + pd.slice(0, 1500));
      }
    } catch (e: any) {}
  });
  for (const comp of ['customercreate', 'customerduplicates']) {
    current = comp;
    await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__' + comp, { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForTimeout(9000);
  }
  console.log('POSTS: ' + posts.join(' ||| ').slice(0, 3000));
  expect(true, 'probe w records').toBe(true);
});
