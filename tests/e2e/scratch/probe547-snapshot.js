#!/usr/bin/env node
/** [SCRUM-547] Snapshot-Probe: Hauptbereich einer Record-Page dumpen.
 *  Nutzung: node tests/e2e/scratch/probe547-snapshot.js <recordPath> [waitMs] */
const { chromium } = require('@playwright/test');
const { execSync } = require('child_process');

function lightningUrl() {
  const raw = execSync('sf org display --target-org Test-Org --json', { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  const instanceUrl = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.instanceUrl;
  return instanceUrl.replace('.my.salesforce.com', '.lightning.force.com');
}

(async () => {
  const recordPath = process.argv[2];
  const waitMs = parseInt(process.argv[3] || '9000', 10);
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ storageState: 'auth/storage-state.json' });
  const page = await ctx.newPage();
  await page.goto(lightningUrl() + recordPath, { waitUntil: 'domcontentloaded' });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.waitForTimeout(waitMs);
  const snap = await page.locator('body').ariaSnapshot();
  const lines = snap.split('\n');
  const mainIdx = lines.findIndex((l) => l.includes('main'));
  console.log(lines.slice(Math.max(0, mainIdx), mainIdx + 130).join('\n'));
  await browser.close();
})().catch((e) => { console.error('FAIL', e.message); process.exit(1); });
