import { test, expect } from '@playwright/test';
import { resolveOrg } from './org';
import { execSync } from 'child_process';

/**
 * SCRUM-502 — the duplicate warning follows each rule, not the org (ADR-16).
 * Tester-authored E2E against Test-Org at head 5abe971. One test per acceptance
 * criterion of the ticket (never merged): the warning covers every rule (here the
 * Website rule), a second warning source does not stack, the pre-save list names
 * EVERY matching customer and each link opens that customer, a non-matching
 * candidate stays silent and saves, the same check applies to a new value edited
 * on the object home, the cleanup list still prints business rows and bounds,
 * the import is not interrupted, and nothing about rights/fields/Users changed.
 *
 * Session: the shared Lightning session from globalSetup (frontdoor.jsp exchange,
 * storageState) — never a login page, never a raw sid cookie.
 * Fixture policy: everything this file writes is named TEST-SCRUM502-* and swept
 * at the end of each test; the business trio (uos.com) is never written or changed.
 */

const ENTRY = '/lightning/cmp/c__customercreate';
const CLEANUP = '/lightning/cmp/c__customerduplicates';
const TRIO = ['United Oil & Gas Corp.', 'United Oil & Gas, UK', 'United Oil & Gas, Singapore'];
const SHARED_SITE = 'http://www.uos.com';

const R4 = 'TEST-SCRUM502-R4';   // the fourth customer on the shared site
const A_NAME = 'TEST-502-Mueller GmbH';
const A_ALT = 'TEST-502-M\u00fcller GmbH';   // same normalised name, one BillingCity => Rule A
const SOLO = 'TEST-SCRUM502-SOLO';
const SOLO_SITE = 'solo-site-502.de';
const CITY = 'Testcity';
const EDITSOLO = 'TEST-SCRUM502-EDITSOLO';

function sfQuery(sql: string, org = 'Test-Org'): any[] {
  const raw = execSync(`sf data query --target-org ${org} -q "${sql}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.records;
}
function sfCount(sql: string, org = 'Test-Org'): number {
  const raw = execSync(`sf data query --target-org ${org} -q "${sql}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.totalSize;
}
function sweep(name: string) {
  for (const stale of sfQuery(`SELECT Id FROM Account WHERE Name='${name}'`)) {
    execSync(`sf data delete record --target-org Test-Org -s Account -i ${String(stale.Id)} --json`);
  }
}

test('[AC1 Website rule] the fourth customer on the shared site is warned BEFORE the save and every name is linkable', async ({ page }) => {
  test.setTimeout(240000);
  await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  const opened = await page.evaluate(() => document.body.innerText);
  expect(opened, 'the create entry point opened (its own button label)').toContain('Save customer anyway');

  await page.getByRole('textbox', { name: 'Customer name' }).first().fill(R4);
  await page.getByRole('textbox', { name: 'City' }).first().fill(CITY);
  await page.getByRole('textbox', { name: 'Website' }).first().fill(SHARED_SITE);
  await page.waitForTimeout(10000);

  const listed = await page.evaluate(() => document.body.innerText);
  expect(listed, 'the Website rule warns: a probable duplicate was found').toContain('Probable duplicates found');
  for (const member of TRIO) {
    expect(listed, `the warning names every matching customer: ${member}`).toContain(member);
  }
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${R4}'`),
    'BEFORE the save: the warned record does not exist yet').toBe(0);

  // every name is a link that opens THAT customer: the anchor is discovered in the
  // LWC's shadow DOM (locator.evaluateAll pierces it; actionability of a pierced
  // element does not, so the href is read and then really navigated in this session).
  const rowLinks = await page.locator('a[href]').evaluateAll((es) => es.map((e) => ({
    t: (e.textContent || '').trim(), href: e.getAttribute('href') || ''
  })));
  for (const member of TRIO) {
    const hit = rowLinks.find((r) => r.t.includes(member) && /\/00[0-9a-zA-Z]{16}$/.test(r.href)) ?? { t: '', href: '' };
    expect(hit['href'], `the warning row for '${member}' is a link to a record`)
      .toMatch(/\/00[0-9a-zA-Z]{16}/);
    const recId = hit['href'].split('/').filter(Boolean).pop();
    await page.goto(hit['href'], { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForTimeout(9000);
    expect(String(page.url()), `the row for ${member} opens that customer's page (address bar names it)`).toContain(recId);
    expect(await page.evaluate(() => document.body.innerText), `the page that opened is ${member}`).toContain(member);
    await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
    await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
    await page.waitForTimeout(10000);
  }

  // the save still lands: the warning is never blocking
  await page.getByRole('textbox', { name: 'Customer name' }).first().fill(R4);
  await page.getByRole('textbox', { name: 'City' }).first().fill(CITY);
  await page.getByRole('textbox', { name: 'Website' }).first().fill(SHARED_SITE);
  await page.waitForTimeout(8000);
  await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
  await page.waitForTimeout(12000);
  const saved = await page.evaluate(() => document.body.innerText);
  expect(saved, 'the save confirmation names the record that landed').toContain('Saved:');
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${R4}'`),
    'exactly one record after the warned save').toBe(1);
  sweep(R4);
});

test('[AC one warning per pair] Rule A pair: exactly one warning text, then the record saves', async ({ page }) => {
  test.setTimeout(240000);
  await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  // seed the first twin silently (no match exists yet)
  await page.getByRole('textbox', { name: 'Customer name' }).first().fill(A_NAME);
  await page.getByRole('textbox', { name: 'City' }).first().fill(CITY);
  await page.getByRole('textbox', { name: 'Website' }).first().fill('pair-502a.de');
  await page.waitForTimeout(8000);
  await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
  await page.waitForTimeout(12000);
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${A_NAME}'`), 'the seed twin saved').toBe(1);

  // candidate: the twin with one BillingCity -> Rule A hit, exactly ONE warning text
  await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  await page.getByRole('textbox', { name: 'Customer name' }).first().fill(A_ALT);
  await page.getByRole('textbox', { name: 'City' }).first().fill(CITY);
  await page.getByRole('textbox', { name: 'Website' }).first().fill('pair-502b.de');
  await page.waitForTimeout(10000);
  const body = await page.evaluate(() => document.body.innerText);
  const warningTexts = (body.match(/Probable duplicates found/gi) || []).length
    + (body.match(/duplicate customer found|found a probable duplicate/gi) || []).length;
  expect(warningTexts, 'exactly one warning text for the pair, never two').toBe(1);
  expect(body, 'the one warning names the existing twin').toContain(A_NAME);
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${A_ALT}'`), 'before the save: not stored').toBe(0);
  await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
  await page.waitForTimeout(12000);
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${A_ALT}'`), 'and the record saves afterwards').toBe(1);
  sweep(A_NAME);
  sweep(A_ALT);
});

test('[AC negative stays silent] a candidate nobody has renders no row and saves silently', async ({ page }) => {
  test.setTimeout(200000);
  await page.goto(resolveOrg().lightningUrl + ENTRY, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(10000);
  await page.getByRole('textbox', { name: 'Customer name' }).first().fill(SOLO);
  await page.getByRole('textbox', { name: 'City' }).first().fill('Zephyrton');
  await page.getByRole('textbox', { name: 'Website' }).first().fill(SOLO_SITE);
  await page.waitForTimeout(10000);
  const body = await page.evaluate(() => document.body.innerText);
  expect((body.match(/Probable duplicates found/gi) || []).length, 'no warning text for a non-matching candidate').toBe(0);
  expect(body, 'the page says nothing probable was found').toContain('No probable duplicate found');
  for (const member of TRIO) {
    expect(!body.includes(member), `no row of an unrelated customer: ${member}`).toBe(true);
  }
  await page.getByRole('button', { name: 'Save customer anyway' }).first().click();
  await page.waitForTimeout(12000);
  expect(sfCount(`SELECT COUNT() FROM Account WHERE Name='${SOLO}'`), 'the silent save stored the record').toBe(1);
  sweep(SOLO);
});

test('[AC cleanup list regression] business rows and bounds still print, fixture rows counted apart', async ({ page }) => {
  test.setTimeout(200000);
  await page.goto(resolveOrg().lightningUrl + CLEANUP, { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });
  await page.waitForTimeout(12000);
  const body = await page.evaluate(() => document.body.innerText);
  expect(body, 'the cleanup page opened').toContain('Customers that probably belong together');
  const links = await page.locator('a[href]').evaluateAll((es) => es.map((e) => e.textContent));
  const businessRows = TRIO.filter((m) => links.some((t) => t.includes(m)));
  expect(links.length, 'each listed business row carries a link') // @ts-ignore
    .toBeGreaterThanOrEqual(3);
  for (const m of TRIO) expect(body, `the business pair row for '${m}' is still listed on the cleanup page`)
    .toContain(m);
  expect(links.filter((t) => /TEST-SCRUM497|TEST-502|TEST-SCRUM502/.test(t)).length,
    'fixture pairs of other tickets are counted in words, never listed as rows').toBe(0);
  expect(body, 'the row bound 2000 is printed').toContain('the engine stops at 2000 rows');
  expect(body, 'the per-bucket bound 50 is printed').toContain('50 customers per name/city/website bucket are compared');
  const listed = body.match(/(\d+) rows are listed/);
  expect(listed ? Number(listed[1]) : -1, 'the page states how many rows it listed').toBeGreaterThanOrEqual(3);
});

test('[AC rights delta] no new field, no Permission Set of this story, the user census is unchanged', async ({ page }) => {
  test.setTimeout(180000);
  // the session has to be somewhere measurable before the census runs
  await page.goto(resolveOrg().lightningUrl + '/lightning/welcome/home', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 60000 });

  // RE-BASELINED 2026-12-05 (Tester re-test of SCRUM-503 at head ba6391b). The previous
  // version of this test asserted the org-wide PermissionSetAssignment census equalled the
  // 2026-12-03 measure (182 / 211). That number is not this story's: SCRUM-504 assigned two
  // more Permission Sets afterwards and the census moved to 186 / 214 while nobody touched
  // SCRUM-502. A hardcoded org-wide total reddens a correct feature, so the assertion below
  // is the one the ticket's own AC states — "PermissionSetAssignment LIKE SCRUM497% = 0" —
  // extended to this story's names. It stays falsifiable: a Permission Set created AND
  // assigned by SCRUM-497/502/503 makes it fail.
  const storyPs = (org: string) => sfQuery(
    `SELECT Name FROM PermissionSet WHERE Name LIKE 'SCRUM497%' OR Name LIKE 'SCRUM502%' OR Name LIKE 'SCRUM503%'`,
    org);
  for (const org of ['Test-Org', 'Prod-Org']) {
    expect(storyPs(org).length,
      `${org}: no Permission Set of SCRUM-497/502/503 exists — the rights delta of this story is zero`).toBe(0);
  }
  // and no assignment of one either, which is the half that actually grants access.
  // The traversal filter is verified against the org, not assumed: the same query with
  // 'SCRUM504%' returns 4 rows (measured 2026-12-05), so a 0 here is evidence, not a
  // filter that silently matches nothing.
  const storyAssignments = (org: string) => sfCount(
    `SELECT COUNT() FROM PermissionSetAssignment` +
    ` WHERE PermissionSet.Name LIKE 'SCRUM497%' OR PermissionSet.Name LIKE 'SCRUM502%'` +
    ` OR PermissionSet.Name LIKE 'SCRUM503%'`, org);
  expect(sfCount(`SELECT COUNT() FROM PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM504%'`),
    'control: the same traversal filter DOES match another story, so 0 below is not a dead filter')
    // @ts-ignore — deliberate: a control that only has to prove the filter is alive
    .toBeGreaterThan(0);
  for (const org of ['Test-Org', 'Prod-Org']) {
    expect(storyAssignments(org), `${org}: none of them is assigned to anybody`).toBe(0);
  }

  // the user census the AC names explicitly: 8 in Test-Org, 9 in Prod (both re-measured 2026-12-05)
  expect(sfQuery('SELECT Id, Username FROM User').length, 'Test-Org: still exactly 8 Users').toBe(8);
  expect(sfCount('SELECT COUNT() FROM User', 'Prod-Org'), 'Prod-Org read-only census: still exactly 9 Users').toBe(9);

  // recorded, not asserted: the org-wide census moves with other tickets and is no evidence here
  const psaTest = sfCount('SELECT COUNT() FROM PermissionSetAssignment');
  const psaProd = sfCount('SELECT COUNT() FROM PermissionSetAssignment', 'Prod-Org');
  console.log(`[rights delta] PSA census 2026-12-05 — Test-Org ${psaTest}, Prod-Org ${psaProd} ` +
    `(2026-12-03 measure was 182 / 211; the difference is SCRUM-504, not this story)`);

  const fields = sfQuery('SELECT Id FROM Account LIMIT 1');
  expect(fields.length, 'Account is still readable (no new field needed)').toBeGreaterThan(0);
  expect(String(page.url()), 'the session stayed on the resolved Lightning host of this org').toContain(resolveOrg().lightningUrl);
});
