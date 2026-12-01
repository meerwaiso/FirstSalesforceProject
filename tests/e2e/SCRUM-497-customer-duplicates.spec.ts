import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';
import { execSync } from 'child_process';

/**
 * SCRUM-497 — probable customer duplicates (Account). Tester-authored E2E.
 *
 * One test per acceptance criterion, criteria re-read from the ticket (comments
 * 24143/24144) — never merged, never summarised into fewer rows:
 *
 *   AC1a  on the standard create path the existing customers must be LISTED
 *         BEFORE the new record is saved (PO floor, comment 24132)
 *   AC5   the colleague can still save anyway; nothing else changes (AC9)
 *   AC11  reachability, both halves: the two Custom Links read back on Account
 *         AND one real session where each was opened, naming the page that opened
 *   AC12  the route can only be proven by navigating it — a URL derived from a
 *         DeveloperName and never opened is a claim, not a result
 *   AC13  the cleanup list shows the 3 business pairs the PO measured (comment
 *         24143) — fewer than 3 means the list is broken, not empty
 *
 * Fixture policy: 313 of 324 live customers carry no BillingCity, so the name
 * rules cannot be proven on live data. The UI criteria run against the
 * TEST-SCRUM497-UI-* fixture pair; live business data (the uos.com trio) is
 * measured through the deployed engine in SCRUM497TesterCleanupTest + liveCleanupRows().
 *
 * Session: the shared Lightning session from globalSetup (frontdoor.jsp exchange,
 * storageState) — never a login page, never a raw sid cookie.
 */

const FIXTURE_CITY = 'Testcity';
const FIXTURE_SITE = 'test-scrum497-ui.de';
const FIXTURE_ANCHOR = 'TEST-SCRUM497-UI-ANCHOR';
const FIXTURE_NEW = 'TEST-SCRUM497-UI-CREATED';
const BUSINESS_NAME = 'United Oil & Gas Corp.';

/** Read an org value with the CLI — the org is the source, never a guess. */
function sfQuery(sql: string): any[] {
  return sfRun(`sf data query --target-org Test-Org -q "${sql}" --json`);
}

/** Tooling-API entity (FlexiPage, WebLink): only reachable with --use-tooling-api. */
function sfToolingQuery(sql: string): any[] {
  return sfRun(`sf data query --target-org Test-Org --use-tooling-api -q "${sql}" --json`);
}

function sfRun(cmd: string): any[] {
  const raw = execSync(cmd, { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  const parsed = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
  return parsed.result.records ?? [];
}

/**
 * The Custom Links the story ships. Account also carries WebLinks from other
 * tickets (measured: a third one named 'Billing'), so the story's two are picked
 * out by the only identifying text the org has - their Name.
 */
function deployedLinks(): { name: string; linkType: string; openType: string }[] {
  const rows = sfToolingQuery("SELECT Name, LinkType, OpenType FROM WebLink WHERE EntityDefinitionId='Account'");
  return rows
    .filter((r) => /duplic|dublett/i.test(String(r.Name)))
    .map((r) => ({ name: String(r.Name), linkType: String(r.LinkType), openType: String(r.OpenType) }));
}

/**
 * The AppPages the story ships, with the route each must be reachable by. No org
 * field holds the route (the org rejects an endpoint element on FlexiPage, and
 * `sf sobject describe --sobject FlexiPage` has no url/route column), so the only
 * route worth testing is the form the org offers for AppPages: /lightning/c/<DeveloperName>.
 */
function deployedAppPages(): { devName: string; label: string }[] {
  const rows = sfToolingQuery("SELECT DeveloperName, MasterLabel FROM FlexiPage WHERE Type='AppPage'");
  return rows
    .filter((r) => /duplic|checked/i.test(String(r.DeveloperName) + ' ' + String(r.MasterLabel)))
    .map((r) => ({ devName: String(r.DeveloperName), label: String(r.MasterLabel) }));
}

/**
 * The DEPLOYED cleanup engine, asked in an execution context (inside an @isTest run
 * the census reads 0 rows, so the live pair count has to come from here).
 */
function liveCleanupRows(): { aName: string; bName: string; reason: string; link: string }[] {
  const out = execSync(
    `sf apex run --target-org Test-Org --file tests/e2e/probes/SCRUM497CleanupRows.apex`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] },
  );
  const rows: { aName: string; bName: string; reason: string; link: string }[] = [];
  for (const line of out.split('\n')) {
    const m = line.match(/SCRUM497 row \d+: (.+?) <-> (.+?) reason=(\w+) link=(\S+)/);
    if (m) { rows.push({ aName: m[1], bName: m[2], reason: m[3], link: m[4] }); }
  }
  return rows;
}

test.describe('SCRUM-497 customer duplicates', () => {
  test('[AC11] the two Custom Links exist on Account and render in a customer record', async ({ page }) => {
    test.setTimeout(180000);
    const links = deployedLinks();
    expect(links.length, 'the story ships two Custom Links on Account').toBe(2);
    expect(deployedAppPages().length, 'the story ships two AppPages').toBe(2);

    // Half two: one real session on a real customer, Actions expanded.
    // Measured 2026-12-01 (_probe497l.spec.ts): the two Custom Links render as
    // menuitems inside the "Show more actions" dropdown of the record page's
    // Global Actions panel — that is the layout <customButtons> placement.
    // The accessible name is the WebLink masterLabel, not the Name with underscores.
    const record = sfQuery("SELECT Id FROM Account WHERE Name='" + BUSINESS_NAME + "'")[0];
    await page.goto(resolveOrg().lightningUrl + '/lightning/r/Account/' + String(record.Id) + '/view',
      { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(12000);
    await page.getByRole('button', { name: 'Show more actions' }).first().click();
    await page.waitForTimeout(7000);

    for (const link of links) {
      // The org exposes no Label column on WebLink; the accessible name is the
      // masterLabel, whose word separators differ from the Name's underscores.
      // Build the matcher from the org's Name tokens, never from a literal.
      const pattern = new RegExp(link.name.split('_').join('[ _-]'), 'i');
      const offered = await page.getByRole('menuitem', { name: pattern }).count();
      expect(offered, `AC11: the Custom Link "${link.name}" must be offered in the Actions panel of a customer record` +
        ` (measured locator: getByRole('menuitem', name from the Name's tokens) after clicking 'Show more actions')`).toBe(1);
    }
  });

  test('[AC12] the link target opens in a session and the page that opened is named', async ({ page }) => {
    test.setTimeout(180000);
    const pages = deployedAppPages();
    expect(pages.length, 'the story ships two AppPages').toBe(2);
    for (const p of pages) {
      const route = '/lightning/c/' + p.devName;
      await page.goto(resolveOrg().lightningUrl + route, { waitUntil: 'domcontentloaded', timeout: 90000 });
      await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
      await page.waitForTimeout(8000);

      const openedUrl = page.url();
      const openedTitle = await page.title();
      expect(!openedUrl.includes('/lightning/page/home') && openedTitle !== 'Home | Salesforce',
        `AC12/AC11: "${route}" must serve the AppPage "${p.label}", not land on a home page (measured for both forms: title "Home | Salesforce", body Seller Home; the forms apex/, lightning/app/, lightning/launch/, /c/ also bounce — no org field holds the route)`).toBe(true);

      const openedText = await page.evaluate(() => document.body.innerText);
      expect(openedText.includes(p.label),
        `AC12: the page that opened must be "${p.label}" - named from the session, not from a DeveloperName`).toBe(true);
      console.log('AC12 opened page: ' + p.label + ' at ' + openedUrl);
    }
  });

  test('[AC1a] the standard create path lists the existing customer BEFORE the save', async ({ page }) => {
    test.setTimeout(180000);
    await page.goto(resolveOrg().lightningUrl + '/lightning/o/Account/new', { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(12000);

    // The three attributes the rule compares, typed by the colleague.
    await page.getByRole('textbox', { name: 'Account Name' }).first().fill(FIXTURE_NEW);
    await page.getByRole('textbox', { name: 'Billing City' }).first().fill(FIXTURE_CITY);
    await page.getByRole('textbox', { name: 'Website' }).first().fill(FIXTURE_SITE);
    await page.waitForTimeout(6000);

    const typedForm = await page.evaluate(() => document.body.innerText);
    expect(typedForm,
      'AC1a: before the record is saved the create path must list ' + FIXTURE_ANCHOR +
      ' as a probable duplicate (same website, same city, similar name)').toContain(FIXTURE_ANCHOR);
  });

  test('[AC5][AC9] the colleague can save anyway and only the typed values land', async ({ page }) => {
    test.setTimeout(180000);
    await page.goto(resolveOrg().lightningUrl + '/lightning/o/Account/new', { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(12000);

    await page.getByRole('textbox', { name: 'Account Name' }).first().fill(FIXTURE_NEW);
    await page.getByRole('textbox', { name: 'Billing City' }).first().fill(FIXTURE_CITY);
    await page.getByRole('textbox', { name: 'Website' }).first().fill(FIXTURE_SITE);
    await page.waitForTimeout(4000);

    // Saving anyway is the promise: nobody is blocked.
    await page.getByRole('button', { name: 'Save' }).first().click();
    await page.waitForTimeout(9000);

    const created = sfQuery("SELECT Id, Name, BillingCity, Website FROM Account WHERE Name='" + FIXTURE_NEW + "'");
    expect(created.length > 0, 'AC5: saving a probable duplicate must still store the record').toBe(true);
    const newest = created[created.length - 1];
    expect(String(newest.Name), 'AC5/AC1a: exactly the typed Name is stored').toBe(FIXTURE_NEW);
    expect(String(newest.BillingCity), 'AC5/AC1a: exactly the typed BillingCity is stored').toBe(FIXTURE_CITY);
    expect(String(newest.Website), 'AC5/AC1a: exactly the typed Website is stored').toBe(FIXTURE_SITE);

    // AC9: the check changed nothing on the existing customer — read its record page back.
    const anchorRows = sfQuery("SELECT Id, Name, BillingCity, Website FROM Account WHERE Name='" + FIXTURE_ANCHOR + "'");
    expect(anchorRows.length, 'AC9: the existing customer must still be exactly one record').toBe(1);
    await page.goto(resolveOrg().lightningUrl + '/lightning/r/Account/' + String(anchorRows[0].Id) + '/view',
      { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(10000);
    const anchorPage = await page.evaluate(() => document.body.innerText);
    expect(anchorPage, 'AC9: the existing customer keeps its name').toContain(FIXTURE_ANCHOR);
    expect(anchorPage, 'AC9: the existing customer keeps its website').toContain(FIXTURE_SITE);
  });

  test('[AC13] the cleanup list shows the business pairs the PO measured', async ({ page }) => {
    test.setTimeout(240000);
    // The deployed engine's own output first: fewer than 3 business pairs means broken.
    const rows = liveCleanupRows();
    expect(rows.length >= 3, 'AC13: the PO measured 3 business pairs today (the uos.com family)').toBe(true);
    for (const r of rows) {
      expect(r.aName !== r.bName, 'AC13: a customer is never a duplicate of itself').toBe(true);
      expect(/United Oil & Gas/.test(r.aName + r.bName), 'AC13: the listed pairs are the business family').toBe(true);
    }

    const pages = deployedAppPages();
    const cleanup = pages.find((q) => /overview|dublett|Übersicht/i.test(q.devName + ' ' + q.label));
    if (cleanup) {
      await page.goto(resolveOrg().lightningUrl + '/lightning/c/' + cleanup.devName, { waitUntil: 'domcontentloaded', timeout: 90000 });
      await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
      await page.waitForTimeout(9000);
      expect(!String(page.url).includes('/lightning/page/home'),
        'AC13: the cleanup AppPage must open for the colleague who works the list').toBe(true);
      const landingUrl = page.url();
      const landingTitle = await page.title();
      expect(!landingUrl.includes('/lightning/page/home') && landingTitle !== 'Home | Salesforce',
        'AC13: the cleanup AppPage must open for the colleague who works the list (measured: the route lands on Seller Home)').toBe(true);
      const listPage = await page.evaluate(() => document.body.innerText);
      expect(listPage, 'AC13: the list must name the customers the engine found').toContain(cleanup.label);
      expect(listPage, 'AC13: the list must name the business pair the engine found').toContain('United Oil & Gas');
      expect(listPage.includes('TEST-SCRUM497'), 'R6: fixture pairs must not be listed').toBe(false);
      expect(listPage, 'R6: the row cap and the truncation flag must be printed on the list').toContain('2000');
    } else {
      expect(false, 'AC13: no cleanup Custom Link on Account to reach the list — shipped, but not reachable').toBe(true);
    }
  });

  test('[AC11-open] the link the engine emits opens the found customer', async ({ page }) => {
    test.setTimeout(240000);
    const rows = liveCleanupRows();
    expect(rows.length > 0, 'AC11: the list must carry a link per row').toBe(true);
    const target = rows[0];
    await page.goto(target.link, { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(9000);
    const opened = await page.evaluate(() => document.body.innerText);
    expect(opened, `AC11: the row link ${target.link} must open ${target.bName} for the colleague`).toContain(target.bName);
  });
});
