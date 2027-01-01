// probe581tab.js -- misst die Tab-Rendition des Monatsreports
// (/lightning/n/<Tab>, Haus-Befund: Named Tab rendert dort direkt).
// CLI hat die PS SCRUM581_Management_Report (tabSettings Visible).
const { chromium } = require('playwright');
const path = require('path');

(async () => {
  const statePath = path.join(__dirname, '..', '..', '..', 'auth', 'storage-state.json');
  const browser = await chromium.launch();
  const ctx = await browser.newContext({
    storageState: statePath,
    viewport: { width: 1280, height: 2400 },
  });
  const page = await ctx.newPage();
  await page.goto(
    'https://resourceful-bear-6f1u4j-dev-ed.trailblaze.lightning.force.com/lightning/n/SCRUM581_Monatsreport',
    { waitUntil: 'domcontentloaded' }
  );
  await page.waitForSelector('.slds-global-header', { timeout: 30000 });
  await page.waitForTimeout(15000); // Controls malen ~6 s nach Header (Haus-Befund)
  const r = await page.evaluate(() => {
    const b = document.body.innerText;
    return {
      url: location.href.slice(0, 100),
      lwcDashboard: !!document.querySelector('c-monthly-training-report'),
      hatMonat2026_12: b.includes('2026-12') || b.includes('Dezember'),
      hatMonatWahl: !!document.querySelector('input[type="month"], select'),
      hatErrorPanel: !!document.querySelector('lightning-overlay, .slds-template__container c-'),
      hatFehler: b.includes('Fehler') || b.includes('Error') || b.includes('kein Zugriff'),
      textProbe: b.slice(0, 400).replace(/\s+/g, ' '),
      title: document.title,
    };
  });
  console.log(JSON.stringify(r, null, 1));
  await browser.close();
})();