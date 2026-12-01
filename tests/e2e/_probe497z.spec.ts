import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

// Probe z (not a verdict): the docs' generated cmp URL carries uid and c__ state params.
// Try the create cmp with uid + a c__newName state param — if the component instantiates
// there, the deployed Custom Links must carry the query (deployable metadata, no code change).
test('[probe497z] cmp with uid+state', async ({ page }) => {
  test.setTimeout(200000);
  const org = resolveOrg();
  const variants = [
    '/lightning/cmp/c__customercreate?uid=probe497',
    '/lightning/cmp/c__customercreate?c__newName=Probe+Klein&uid=probe497',
  ];
  let anyHost = false;
  for (const v of variants) {
    await page.goto(org.lightningUrl + v, { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(10000);
    const info = await page.evaluate(() => {
      const hosts = [...document.body.querySelectorAll('*')].filter((e) => /customer/i.test(e.tagName));
      let shadowLen = 0;
      hosts.forEach((e) => { if (e.shadowRoot) shadowLen += (e.shadowRoot.textContent || '').trim().length; });
      return { hosts: hosts.map((e) => e.tagName), shadowLen: shadowLen };
    });
    console.log('VARIANT: ' + v + ' url=' + page.url() + ' hosts=' + info.hosts.join(',') + ' shadowLen=' + info.shadowLen);
    if (info.hosts.length > 0) anyHost = true;
  }
  expect(anyHost, 'probe z: one of the uid/state variants must host the component').toBe(true);
});
