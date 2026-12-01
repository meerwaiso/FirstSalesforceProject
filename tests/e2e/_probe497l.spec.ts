import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';

/**
 * SCRUM-497 probe l: the Actions panel itself. Click 'Show more actions',
 * then print every button and the aria lines around Global Actions.
 * Also names the four tab headers.
 */

const REC = resolveOrg().lightningUrl + '/lightning/r/Account/001WU0000242xNLYAY/view';

test('[probe l] actions panel contents after expanding', async ({ page, browserName }) => {
  test.setTimeout(300000);
  expect(browserName).toBe('chromium');

  await page.goto(REC, { waitUntil: 'domcontentloaded' });
  await page.waitForSelector('.slds-global-header', { timeout: 60000 });
  await page.waitForTimeout(5000);

  const tabs = await page.locator('a.tabHeader, .slds-tabHeader, [role=tab]').evaluateAll(async (els: any[]) => {
    const out: string[] = [];
    for (const el of els) out.push((el.textContent || '').replace(/\s+/g, ' ').trim());
    return out;
  });
  console.log('PROBE tabs=' + JSON.stringify(tabs));

  const more = page.getByRole('button', { name: 'Show more actions' }).first();
  if (await more.count() > 0) {
    await more.click();
    await page.waitForTimeout(6000);
    console.log('PROBE clicked Show more actions');
  } else {
    console.log('PROBE no Show more actions button');
  }

  const snap = await Promise.race([page.ariaSnapshot(), (async () => {
    await page.waitForTimeout(20000);
    return 'TIMED_OUT_20s';
  })()]);
  const lines = String(snap).split('\n');
  const idx: number[] = [];
  for (let i = 0; i < lines.length; i++) if (/global actions|show more actions/i.test(lines[i])) idx.push(i);
  const around: string[] = [];
  for (const i of idx) for (let j = Math.max(0, i - 3); j < Math.min(lines.length, i + 30); j++) around.push(lines[j]);
  console.log('PROBE actionsPanel=' + JSON.stringify([...new Set(around)].slice(0, 45)));

  const btns = await page.locator('button, .slds-button, [role=button]').evaluateAll(async (els: any[]) => {
    const out: string[] = [];
    for (const el of els) {
      const t = ((await el.getAttribute('aria-label')) || el.textContent || '').replace(/\s+/g, ' ').trim();
      if (t) out.push(t);
    }
    return out;
  });
  console.log('PROBE buttonsAfterExpand=' + JSON.stringify([...new Set(btns)].slice(0, 90)));

  const iframes = await page.frames();
  console.log('PROBE frames=' + JSON.stringify(iframes.map((f: any) => f.url()).slice(0, 10)));
});
