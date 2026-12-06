import { test, expect, Page } from '@playwright/test';
import { execSync } from 'child_process';

/**
 * [SCRUM-508] Retest der Platzierung (Architect-Handoff 24350):
 * O1-Aktivierungsfrage (Record Page: Buttons auf echtem Datensatz?),
 * AC1 Tab-Navigation, AC11 Finanz-Ansicht. Seed/Cleanup = 507-Artefakte (auf master).
 */

function sfQuery(sql: string): any[] {
  const raw = execSync(`sf data query --target-org Test-Org -q "${sql}" --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.records;
}

function sfCount(sql: string): number {
  const raw = execSync(`sf data query --target-org Test-Org -q "${sql}" --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.totalSize;
}

async function dismissGuidance(page: Page) {
  const dlg = page.getByRole('dialog', { name: /Try the new Salesforce Setup/i });
  if (await dlg.count()) {
    await dlg.getByRole('button').first().click({ timeout: 5000 }).catch(() => {});
    await page.waitForTimeout(500);
  }
}

async function shellUp(page: Page) {
  try {
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 40000 });
  } catch {}
  await page.waitForTimeout(6000);
  await dismissGuidance(page);
}

test.describe('[SCRUM-508] Retest Platzierung', () => {
  test.describe.configure({ timeout: 240000 });

  let decId: string;
  let decName: string;

  test.beforeAll(() => {
    execSync('sf apex run --file tests/e2e/scr507-seed.apex --target-org Test-Org --json', {
      encoding: 'utf-8',
      timeout: 300000,
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    const rows = sfQuery(
      'SELECT Id, Name FROM Commission_Statement__c ' +
        'WHERE Period_Month__c = 2026-12-01 ORDER BY Name'
    );
    expect(rows.length, 'Dezember-Fixture geseedet').toBe(1);
    decId = rows[0].Id;
    decName = rows[0].Name;
  });

  test.afterAll(() => {
    try {
      execSync('sf apex run --file tests/e2e/scr507-cleanup.apex --target-org Test-Org --json', {
        encoding: 'utf-8',
        timeout: 300000,
        stdio: ['pipe', 'pipe', 'pipe'],
      });
    } catch (e) {
      console.log('CLEANUP_WARNING: ' + String(e).slice(0, 300));
    }
    try {
      console.log(
        `POST_RUN_COUNT statements_total=${sfCount('SELECT COUNT() FROM Commission_Statement__c')} fixture_deals=${sfCount("SELECT COUNT() FROM Opportunity WHERE Name LIKE 'TEST-SCRUM507-E2E%'")}`
      );
    } catch {}
  });

  test('O1: Record Page — Aktionskarte auf echtem Datensatz (Freigeben/Neu berechnen)', async ({
    page,
  }) => {
    await page.goto('/lightning/r/Commission_Statement__c/' + decId + '/view', {
      waitUntil: 'domcontentloaded',
      timeout: 90000,
    });
    await shellUp(page);
    const body = (await page.evaluate(() => document.body.innerText)).replace(/\s+/g, ' ');
    console.log('RECORD508>>>' + body.slice(0, 1500) + '<<<');
    console.log(
      'O1_MEASURE name=' +
        body.includes(decName) +
        ' freigeben=' +
        body.includes('Freigeben') +
        ' neuBerechnen=' +
        body.includes('Neu berechnen') +
        ' gesamtprovision=' +
        body.includes('Gesamtprovision') +
        ' statusBadge=' +
        body.includes('Status') +
        ' mitarbeiterTeam=' +
        body.includes('Mitarbeiter-Team')
    );
    // Kopfzeilen-Buttons dumpen (Launcher-Kandidaten, keine Rate-Locators)
    const headerButtons = await page
      .locator('.slds-global-header button, .slds-global-header [role="button"]')
      .evaluateAll((els) =>
        els.map((e) => (e.getAttribute('aria-label') || e.textContent || '').trim()).filter(Boolean)
      );
    console.log('HEADER_BUTTONS>>>' + JSON.stringify(headerButtons.slice(0, 15)) + '<<<');
  });

  test('AC1/AC11: Tabs erreichbar — Statements-Home und Finanz-Ansicht', async ({ page }) => {
    // AC1: Object-Tab-Home rendert die Abrechnungs-Liste
    await page.goto('/lightning/o/Commission_Statement__c/home', {
      waitUntil: 'domcontentloaded',
      timeout: 90000,
    });
    await shellUp(page);
    const homeBody = (await page.evaluate(() => document.body.innerText)).replace(/\s+/g, ' ');
    console.log('AC1_HOME>>>' + homeBody.slice(0, 600) + '<<<');
    console.log('AC1_MEASURE tabLabel=' + homeBody.includes('Provisionsabrechnungen') + ' record=' + homeBody.includes(decName));

    // AC11: Finanz-Ansicht rendert die Karte (gleicher View wie 507-E2E)
    await page.goto('/lightning/n/Commission_Finance_Overview', {
      waitUntil: 'domcontentloaded',
      timeout: 90000,
    });
    await shellUp(page);
    await expect(page.getByText('Provision je Team und Monat')).toBeVisible({ timeout: 30000 });
    const table = page.locator('table').first();
    await expect(table).toBeVisible({ timeout: 15000 });
    console.log('AC11_CARD=rendered; TABLE>>>' + (await table.innerText()).replace(/\n/g, ' | ').slice(0, 400) + '<<<');
  });
});