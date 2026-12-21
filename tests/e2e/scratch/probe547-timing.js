#!/usr/bin/env node
/** [SCRUM-547] Zeitlicher Probe: CSS-Locator vs. Role-Locator auf der Move-Record-Page.
 *  Fragt: Rendert der Body langsam (Zeit) — oder ist er per CSS nicht erreichbar
 *  (Shadow-Root), aber per Role (AX-Tree)? */
const { chromium } = require('@playwright/test');
const { execSync } = require('child_process');

function lightningUrl() {
  const raw = execSync('sf org display --target-org Test-Org --json', { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  const instanceUrl = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.instanceUrl;
  return instanceUrl.replace('.my.salesforce.com', '.lightning.force.com');
}

(async () => {
  const recordPath = process.argv[2] || '/lightning/r/Realignment_Move__c/a0bWU00000818etYAA/view';
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ storageState: 'auth/storage-state.json' });
  const page = await ctx.newPage();
  await page.goto(lightningUrl() + recordPath, { waitUntil: 'domcontentloaded' });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  const t0 = Date.now();
  for (let i = 0; i < 10; i++) {
    const cssTablist = await page.locator('main [role=tablist]').count().catch(() => -1);
    const cssH1 = await page.locator('main h1').count().catch(() => -1);
    const roleTablist = await page.getByRole('tablist').count().catch(() => -1);
    const roleTabDetails = await page.getByRole('tab', { name: 'Details' }).count().catch(() => -1);
    const roleH1 = await page.getByRole('heading', { level: 1 }).count().catch(() => -1);
    const mainHtml = await page.evaluate(() => {
      const m = document.querySelector('main');
      return m ? m.innerHTML.length : -1;
    }).catch(() => -2);
    console.log(`t+${((Date.now() - t0) / 1000).toFixed(0)}s  css[tablist]=${cssTablist} css[h1]=${cssH1}  role[tablist]=${roleTablist} role[tab:Details]=${roleTabDetails} role[h1]=${roleH1}  main.innerHTML=${mainHtml}`);
    if (roleTabDetails > 0) break;
    await page.waitForTimeout(4000);
  }
  await browser.close();
})().catch((e) => { console.error('FAIL', e.message); process.exit(1); });
