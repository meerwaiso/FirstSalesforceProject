// probe580page.js -- misst den Aktivierungs-Zustand der Account-Recordpage
// (Uebersicht-Komponente vs. Standard-Chrome). House-Probe-Muster 577.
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
    'https://resourceful-bear-6f1u4j-dev-ed.trailblaze.lightning.force.com/lightning/r/Account/001WU00002RAPhJYAX/view',
    { waitUntil: 'domcontentloaded' }
  );
  await page.waitForSelector('.slds-global-header', { timeout: 30000 });
  await page.waitForTimeout(8000); // Controls malen ~6 s nach Header (Haus-Befund)
  const r = await page.evaluate(() => {
    const b = document.body.innerText;
    return {
      url: location.href.slice(0, 90),
      lwcOverview: !!document.querySelector('c-account-qualification-overview'),
      hatModellX: b.includes('TEST-SCRUM578 Modell X'),
      hatModellZ: b.includes('TEST-SCRUM580 Modell Z'),
      hatAccountName: b.includes('TEST-SCRUM578 Firma A'),
      header: !!document.querySelector('.slds-page-header'),
      tabs: Array.from(document.querySelectorAll('[role="tab"]')).map((t) => t.textContent.trim()).slice(0, 6),
      title: document.title,
    };
  });
  console.log(JSON.stringify(r, null, 1));
  await browser.close();
})();