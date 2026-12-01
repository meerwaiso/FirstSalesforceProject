import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';
import { writeFileSync } from 'node:fs';

// Probe x (not a verdict): dump the full cmp component-definition body Lightning
// delivers for c__customercreate (probe t saw 6385 bytes) so we can read what the
// org compiled/served — and where it says it failed.
test('[probe497x] cmp def dump', async ({ page }) => {
  test.setTimeout(180000);
  const bodies: string[] = [];
  const listener = async (resp: any) => {
    try {
      const u = resp.url();
      if (u.includes('auraCmpDef') && /markup%3A%2F%2Fc%3Acustomercreate|markup:\/\/c:customercreate/.test(u)) {
        try {
          const buf = await resp.body();
          if (buf) bodies.push(buf.toString('utf8'));
        } catch (e: any) {}
      }
    } catch (e: any) {}
  };
  page.on('response', listener);
  await page.goto(resolveOrg().lightningUrl + '/lightning/cmp/c__customercreate', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(12000);
  const joined = bodies.join('\n//===NEXT===//\n');
  if (joined) writeFileSync('.e2e-run/cmpdef-create.txt', joined);
  console.log('DEF COUNT: ' + bodies.length + ' TOTAL CHARS: ' + joined.length);
  expect(bodies.length > 0, 'probe x: def body must have been captured').toBe(true);
});
