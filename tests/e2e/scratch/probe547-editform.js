#!/usr/bin/env node
/** [SCRUM-547] Probe: Move-Record-Page — Details-Felder + Edit-Formular-Comboboxen.
 *  Fragt: Sind Status__c / Decision__c im Layout bzw. Edit-Formular vorhanden? */
const { chromium } = require('@playwright/test');
const { execSync } = require('child_process');

function lightningUrl() {
  const raw = execSync('sf org display --target-org Test-Org --json', { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  const instanceUrl = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.instanceUrl;
  return instanceUrl.replace('.my.salesforce.com', '.lightning.force.com');
}

(async () => {
  const recordPath = process.argv[2];
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ storageState: 'auth/storage-state.json' });
  const page = await ctx.newPage();
  await page.goto(lightningUrl() + recordPath, { waitUntil: 'domcontentloaded' });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.getByRole('tab', { name: 'Details' }).first().waitFor({ state: 'visible', timeout: 30000 });
  await page.waitForTimeout(3000);

  // Details-Tabpanel: alle Listitem-Texte
  const panel = page.getByRole('tabpanel', { name: /Details/i }).first();
  const items = await panel.locator('li, [role=listitem]').allTextContents().catch(async () => {
    const snap = await panel.ariaSnapshot();
    return snap.split('\n').filter((l) => /listitem|text:/.test(l)).map((l) => l.trim());
  });
  console.log('=== Details-Felder ===');
  console.log(items.slice(0, 40).join('\n'));

  // Guidance weg, dann Edit
  const dlg = page.getByRole('dialog', { name: /Try the new/i });
  if ((await dlg.count()) > 0) await dlg.getByRole('button').first().click({ timeout: 5000 }).catch(() => {});
  const edit = page.getByRole('button', { name: 'Edit', exact: true }).first();
  await edit.click({ timeout: 15000 });
  await page.waitForTimeout(4000);

  const combos = await page.getByRole('combobox').all();
  console.log('=== Edit-Formular: Comboboxe ===');
  for (const c of combos) {
    console.log('-', JSON.stringify(await c.getAttribute('name').catch(() => null)), '|', JSON.stringify(await c.getAttribute('aria-label').catch(() => null)), '|', JSON.stringify((await c.getAttribute('value').catch(() => null))));
  }
  const save = await page.getByRole('button', { name: 'Save' }).count();
  const cancel = await page.getByRole('button', { name: 'Cancel' }).count();
  console.log('Save-Buttons:', save, 'Cancel-Buttons:', cancel);
  await browser.close();
})().catch((e) => { console.error('FAIL', e.message); process.exit(1); });
