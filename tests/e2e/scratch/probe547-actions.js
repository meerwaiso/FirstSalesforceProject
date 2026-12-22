#!/usr/bin/env node
/**
 * [SCRUM-547] Interactive probe: plan record page — Quick-Action-Platzierung.
 * Frage: Ist die LWC „Vorschau berechnen" auf der Record Page platziert
 * (Highlight-Panel / Aktionsleiste / „Show more actions"-Overflow)?
 * Nutzt auth/storage-state.json (Haus-Muster scripts/probe-locators.js).
 */
const { chromium } = require('@playwright/test');
const { execSync } = require('child_process');
const fs = require('fs');

const AUTH = 'auth/storage-state.json';

function lightningUrl() {
  const raw = execSync('sf org display --target-org Test-Org --json', {
    encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'],
  });
  const instanceUrl = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.instanceUrl;
  return instanceUrl.replace('.my.salesforce.com', '.lightning.force.com');
}

(async () => {
  const recordPath = process.argv[2] || '/lightning/r/a0cWU000002b7kXYAQ/view';
  const base = lightningUrl();
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ storageState: AUTH });
  const page = await ctx.newPage();
  await page.goto(base + recordPath, { waitUntil: 'domcontentloaded' });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.waitForTimeout(9000); // Haus: Controls malen ~6 s nach dem Header

  // Guidance-Dialog wegraeumen (Haus-Falle: Backdrop faengt Pointer-Events)
  for (const btn of ['Dismiss', 'Snooze In-App Guidance']) {
    const b = page.getByRole('button', { name: btn });
    if (await b.count() && await b.first().isVisible().catch(() => false)) {
      await b.first().click().catch(() => {});
      await page.waitForTimeout(1500);
    }
  }

  const snap0 = await page.locator('body').ariaSnapshot();
  console.log('=== Vorschau-Text auf Seite?', /Vorschau/i.test(snap0), '===');
  const showMore = page.getByRole('button', { name: 'Show more actions' });
  if (await showMore.count()) {
    await showMore.first().click();
    await page.waitForTimeout(2500);
    const snap1 = await page.locator('body').ariaSnapshot();
    // nur Menü-nahe Zeilen ausgeben
    const lines = snap1.split('\n').filter((l) => /menuitem|option|Vorschau|Wiederhol|action/i.test(l));
    console.log('=== Nach „Show more actions" (Menüzeilen) ===');
    console.log(lines.slice(0, 40).join('\n'));
  } else {
    console.log('Kein „Show more actions"-Button.');
  }
  const final = await page.locator('body').ariaSnapshot();
  console.log('=== Final: Vorschau/Verschiebe-Texte ===');
  console.log(final.split('\n').filter((l) => /Vorschau|Realign|Umzug|Regionsum/i.test(l)).slice(0, 20).join('\n') || '(keine Treffer)');
  await browser.close();
})().catch((e) => { console.error('PROBE FAIL', e.message); process.exit(1); });
