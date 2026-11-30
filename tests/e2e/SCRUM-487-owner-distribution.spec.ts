import { test, expect } from '@playwright/test';
import { execFileSync } from 'child_process';
import * as processRef from 'process';
import { resolveOrg } from './org';
import { openRecordDetails } from './record-page';

/**
 * [SCRUM-487] Owner distribution at the UI edge — a colleague types a lead
 * into Lightning, enters a postal code of one region, saves.
 *
 * AC1  manual creation: the saved lead gets an Owner, that Owner is in the
 *      region the postal code resolves to, and nothing else on the lead is
 *      filled by the mechanism.
 * AC2  website source (internal half): a lead marked Lead Source = Web
 *      through the same save gets the same automatic Owner. The external
 *      Web-to-Lead web form is NOT covered here — no such form exists in
 *      this org (see the ticket comment), so that row stays UNTESTED.
 * AC15 traceability: reason, date and previous owner are visible on the
 *      record after a reload (Details tab), not only in the org.
 *
 * Locators are probe-verified (Accessibility.getFullAXTree on
 * /lightning/o/Lead/new, 2026-11-30): the new-record form renders
 *   textbox "Last Name", textbox "Zip/Postal Code", combobox "Lead Source",
 *   buttons "Save" and "Save & New".
 * Field values on the record Details tab are read through the house pattern
 * div.slds-form-element → .test-id__field-value (SCRUM-416).
 */

const ORG = 'Test-Org';
const TAG = 'TEST-SCRUM-487-UI';
const REGION_NAME = 'TEST-487-UI';
const POSTAL_PREFIX = '94';
const POSTAL_CODE = '94101';
// A User that is NOT the session user (the CLI user is devops-agent /
// 005WU000017tEKLYA2), so "an Owner was assigned by the mechanism" cannot be
// confused with the platform default OwnerId = CreatedById.
const REGION_REP = '005WU000017tBhRYAU';
const SESSION_USER = '005WU000017tEKLYA2';

const sfExecOpts = {
  encoding: 'utf8',
  stdio: ['pipe', 'pipe', 'pipe'],
  maxBuffer: 16 * 1024 * 1024,
  env: { ...processRef.env, FORCE_COLOR: '0', NO_COLOR: '1' },
};
function sfRaw(args: string[]): string {
  try {
    return execFileSync('sf', args, sfExecOpts);
  } catch {
    return '';
  }
}
function sfJsonOf(args: string[]): any {
  const out = sfRaw(args);
  const start = out.indexOf('{');
  const cut = out.lastIndexOf('}');
  if (start < 0 || cut < start) throw new Error(`sf ${args.join(' ')} produced no JSON:\n${out}`);
  return JSON.parse(out.slice(start, cut + 1));
}
function queryRecords(soql: string): any[] {
  const d = sfJsonOf(['data', 'query', '-o', ORG, '-q', soql, '--json']);
  const r = d.result ?? d;
  if (r.records === undefined) {
    throw new Error(`SOQL ${soql} -> ${JSON.stringify(d).slice(0, 400)}`);
  }
  return r.records;
}
function createRecord(sobject: string, values: string): string {
  const out = sfRaw([
    'data', 'create', 'record', '-o', ORG, '-s', sobject, '-v', values, '--json',
  ]);
  const m = out.match(/"id"\s*:\s*"([0-9a-zA-Z]{15,18})"/);
  expect(m, `seeding ${sobject} ${values} must return an Id; CLI output:\n${out.slice(0, 500)}`).toBeTruthy();
  return m ? m[1] : '';
}
function deleteRecord(sobject: string, id: string): void {
  if (!id) return;
  sfRaw(['data', 'delete', 'record', '-o', ORG, '-s', sobject, '-i', id, '--json']);
}

let regionRowId = '';
let rosterRowIds: string[] = [];
let leadIds: string[] = [];

async function ensureConfigWorld() {
  // Region row for the postal prefix. `Name` on these config objects is an
  // AutoNumber (measured: existing roster rows are named DM-0002/DM-0003), so
  // it is not settable — rows are identified by their own content instead.
  const existingRegion = queryRecords(
    `SELECT Id FROM SalesRegionAssignment__c WHERE Region_Name__c='${REGION_NAME}'`
  );
  regionRowId = existingRegion[0]?.Id ?? createRecord(
    'SalesRegionAssignment__c',
    `Region_Name__c=${REGION_NAME} Postal_Areas__c=${POSTAL_PREFIX}`,
  );

  // One roster row: the region has exactly one colleague, the region rep.
  const existingRoster = queryRecords(
    `SELECT Id FROM DiscountApprovalManager__c WHERE Region__c='${regionRowId}' AND Rep__c='${REGION_REP}'`
  );
  if (existingRoster.length === 0) {
    rosterRowIds.push(createRecord(
      'DiscountApprovalManager__c',
      `Rep__c=${REGION_REP} Region__c=${regionRowId} Rotation_Seq__c=1`,
    ));
  }
}

/** The Lead the UI just created, read back out of the org. */
function readUiLead(lastName: string): any {
  const recs = queryRecords(
    `SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c, Owner_Distributed__c, ` +
    `Owner_Change_On__c, Owner_Prev__c, Status, Email, Phone, Description, Company, Street, City, Country, PostalCode, LeadSource ` +
    `FROM Lead WHERE LastName='${lastName}'`
  );
  expect(recs.length, `the UI save must leave exactly one Lead named ${lastName} in ${ORG} (got ${recs.length})`).toBe(1);
  return recs[0];
}

function houseFieldValue(page: any, label: string): Promise<string> {
  return (async () => {
    const forms = page.locator('div.slds-form-element');
    const n = await forms.count();
    for (let i = 0; i < n; i++) {
      const t = (await forms.nth(i).innerText().catch(() => '')) ?? '';
      if (t.includes(label)) {
        const value = forms.nth(i).locator('.test-id__field-value').first();
        await value.waitFor({ state: 'attached', timeout: 15000 });
        return ((await value.innerText()).trim());
      }
    }
    throw new Error(`kein div.slds-form-element carrying label "${label}" on the Details tab`);
  })();
}

async function createLeadViaUi(page: any, lastName: string, leadSource: string | null) {
  await page.goto('/lightning/o/Lead/new', { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  const lastNameField = page.getByLabel(/Last Name/).first();
  await expect(lastNameField, 'the new-Lead form must offer the required Last Name field').toBeVisible({ timeout: 30000 });
  await lastNameField.fill(lastName);

  const postal = page.getByLabel(/Zip\/Postal Code/).first();
  await expect(postal, 'the new-Lead form must offer the postal-code field the region is derived from').toBeVisible({ timeout: 30000 });
  await postal.fill(POSTAL_CODE);

  if (leadSource) {
    // "Lead Source" is a picklist combobox: clicking it opens the option list
    // and the value is chosen from role=option (fill() is refused on a
    // combobox — measured on this very form).
    const src = page.getByRole('combobox', { name: 'Lead Source' }).first();
    await expect(src, 'the new-Lead form must offer Lead Source').toBeVisible({ timeout: 30000 });
    await src.click();
    const option = page.getByRole('option', { name: leadSource }).first();
    await expect(option, `entering Lead Source '${leadSource}' must offer that picklist value`).toBeVisible({ timeout: 15000 });
    await option.click();
  }

  const company = page.getByRole('textbox', { name: 'Company' }).first();
  await expect(company, 'the new-Lead form offers Company (required in this layout)').toBeVisible({ timeout: 30000 });
  await company.fill(`${TAG}-Company`);

  const save = page.getByRole('button', { name: 'Save' }).first();
  await expect(save, 'the new-Lead form must offer Save').toBeVisible({ timeout: 30000 });
  await save.click();
  await page.waitForTimeout(3000);

  // A rejected save shows the "We hit a snag" panel naming the offending
  // fields — that is a failure of the fixture, never a silent pass.
  const snag = page.locator('records-record-edit-error').first();
  await expect(snag, 'the save must not be refused by the form').notToBeVisible();
}

test.describe('[SCRUM-487] Owner distribution — colleague types the lead in the UI (AC1, AC2, AC15)', () => {
  test.beforeAll(async () => {
    // Leftovers of an earlier run would make the count assertions wrong.
    for (const stale of queryRecords(`SELECT Id FROM Lead WHERE LastName LIKE '${TAG}%'`)) {
      deleteRecord('Lead', stale.Id);
    }
    await ensureConfigWorld();
  });

  test('AC1: saved lead with a region postal code gets the region Owner, nothing else filled', async ({ page }) => {
    const lastName = `${TAG}-AC1`;
    await createLeadViaUi(page, lastName, null);

    const lead = await readUiLead(lastName);
    leadIds.push(lead.Id);

    // The Owner is the region colleague — and not the creating user, which is
    // the platform default and would pass without any distribution.
    expect(lead.OwnerId, 'AC1: the saved lead must carry an Owner').toBeTruthy();
    expect(lead.OwnerId, `AC1: that Owner must be the colleague of region ${REGION_NAME} (got ${lead.OwnerId})`).toBe(REGION_REP);
    expect(lead.OwnerId, 'AC1: the mechanism, not the creator, took the lead').notToBe(SESSION_USER);

    // The trace states why.
    expect(lead.Owner_Distribution__c, 'AC1/AC15: reason must be the region rule').toBe('Region');
    expect(lead.Owner_Region__c, 'AC1/AC15: region must be the one the postal code resolves to').toBe(REGION_NAME);
    expect(lead.Owner_Distributed__c, 'AC1/AC15: marked as automatically distributed').toBe(true);
    expect(lead.Owner_Prev__c, 'AC1: a lead at creation was never already owned').toBeNull();
    expect(lead.Owner_Change_On__c, 'AC15: the trace date must be set').toBeTruthy();
    const ageMinutes = (Date.now() - Date.parse(String(lead.Owner_Change_On__c))) / 60000;
    expect(ageMinutes, `AC15: the trace date is the save, not a later re-derivation (age ${Math.round(ageMinutes)} min)`).toBeLessThanOrEqual(10);

    // Nothing else on the lead came from the mechanism. Company carries the
    // typed value because this org's layout requires it — it must not have
    // been overwritten, and Email/Phone/... stay empty.
    expect(lead.Company, 'AC1/AC16: Company keeps exactly what was typed').toBe(`${TAG}-Company`);
    expect(lead.PostalCode, 'AC1/AC16: the typed postal code is what the region came from, unchanged').toBe(POSTAL_CODE);
    for (const field of ['Email', 'Phone', 'Description', 'Street', 'City', 'Country']) {
      expect(lead[field], `AC1/AC16: ${field} must stay empty — only the Owner and the trace are written`).toBeNull();
    }
    expect(lead.Status, 'AC16: the mechanism must not touch Status').toBe('Open - Not Contacted');
    expect(leadLeadSourceValue(lead), 'AC16: the mechanism must not invent a Lead Source').toBeNull();
  });

  test('AC2 (internal half): a lead entered as Lead Source = Web gets the same automatic Owner', async ({ page }) => {
    const lastName = `${TAG}-AC2`;
    await createLeadViaUi(page, lastName, 'Web');

    const lead = await readUiLead(lastName);
    leadIds.push(lead.Id);
    expect(lead.OwnerId, 'AC2: the web-marked lead also leaves the UI with an Owner').toBe(REGION_REP);
    expect(lead.Owner_Distribution__c, 'AC2: same reason as a typed lead').toBe('Region');
    expect(lead.Owner_Region__c, 'AC2: same region as a typed lead').toBe(REGION_NAME);
  });

  test('AC15: reason, region and date are visible on the record after a reload', async ({ page }) => {
    const lastName = `${TAG}-AC1`;
    const recs = queryRecords(`SELECT Id FROM Lead WHERE LastName='${lastName}'`);
    expect(recs.length, 'AC15 needs the AC1 record to read in the UI').toBe(1);

    await openRecordDetails(page, `/lightning/r/Lead/${recs[0].Id}/view`);
    const reason = await houseFieldValue(page, 'Owner Distribution');
    const region = await houseFieldValue(page, 'Owner region');
    const date = await houseFieldValue(page, 'Date');
    expect(reason, 'AC15: the reason is rendered in the Details tab').toBe('Region');
    expect(region, 'AC15: the region is rendered in the Details tab').toBe(REGION_NAME);
    expect(date, 'AC15: a date is rendered (empty values render as no text)').notToBe('');
  });

  test.afterAll(async () => {
    for (const id of leadIds) deleteRecord('Lead', id);
    for (const id of queryRecords(`SELECT Id FROM Lead WHERE LastName LIKE '${TAG}%'`)) {
      deleteRecord('Lead', id);
    }
    for (const id of rosterRowIds) deleteRecord('DiscountApprovalManager__c', id);
    for (const id of queryRecords(
      `SELECT Id FROM DiscountApprovalManager__c WHERE Region__c='${regionRowId}'`
    )) {
      deleteRecord('DiscountApprovalManager__c', id);
    }
    if (regionRowId) deleteRecord('SalesRegionAssignment__c', regionRowId);
    for (const id of queryRecords(`SELECT Id FROM SalesRegionAssignment__c WHERE Region_Name__c='${REGION_NAME}'`)) {
      deleteRecord('SalesRegionAssignment__c', id);
    }
  });
});

function leadLeadSourceValue(l: any): any {
  return l?.LeadSource ?? null;
}
