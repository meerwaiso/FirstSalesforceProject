import { test, expect } from "@playwright/test";
import { execSync } from "node:child_process";
import {
  openRecordDetails,
  expectFieldVisible,
  startInlineEdit,
  saveInlineEdit
} from "./record-page";

/**
 * [TESTER][SCRUM-483] Verkaufs-Angabe Uebertragung — the UI halves of the story.
 *
 * ADR: docs/SCRUM-483-design.md · Tester notes: docs/SCRUM-483-notizen-tester.md
 *
 * COVERED HERE (only a real session can show these):
 *   AC3  the Fallback-Config row is READABLE and EDITABLE by the session user:
 *        the German labels render, the Lookup picker accepts the successor, the
 *        save lands, and the NEW value survives a full reload plus an org
 *        read-back (Fallback_User__c moved, LastModifiedDate advanced, note
 *        untouched) — entry AND save AND persistence, never just entry.
 *   AC8  the trail object's tab is ONE place the office can open, and a row in
 *        it carries the German column labels and the real persons.
 *
 * NOT HERE — measured in Apex (Scr483TesterRegressionTest / Scr483TesterFallbackFlsTest)
 *   or reported as a gap, with the reason:
 *   AC1/AC4/AC5/AC9/AC10 need a DEACTIVATED fixture person. Reproduced by a
 *     second route: `sf data create record -s User ... ProfileId=<Standard User>`
 *     -> LICENSE_LIMIT_EXCEEDED (the Developer Edition org's 2 Salesforce
 *     licences are both held by System Administrators; house gap, as in
 *     SCRUM-417 §4c). No second session can be opened here either, so the
 *     NEGATIVE permission halves live in Apex (System.runAs), never here.
 *   AC1/AC7 "within one hour" is NOT COVERED by any artefact this round:
 *     Test-Org has 5 CronTrigger entries and none of them is SCRUM-483's
 *     (measured 2026-11-28 by Apex SOQL over CronTrigger — `sf data query`
 *     cannot reach CronTrigger: INVALID_TYPE). The schedule is DevOps' org
 *     step (design §11), so this is an open item for DevOps, not a defect.
 *
 * Locators VERIFIED by probe on 2026-11-28:
 *   - record page of a custom object: /lightning/r/<Object>/<id>/view renders
 *     tabs Related | Details; Details needed before any field (house helper).
 *   - 'Fallback-person' is a Lookup to User: the inline editor offers a picker;
 *     the option carries the person's NAME, so the option is addressed by role
 *     + name and the org read-back afterwards maps id -> name.
 *   - trail list view: /lightning/o/SalesDepartureHandover__c/list?filterName=Recent
 *     renders the rows in a shadow root -> ariaSnapshot, and getByRole('row').
 */

const TAG = "TEST-SCRUM483-E2E";
const FALLBACK_LABEL = "Fallback-person"; // label read back from the org (Fallback_User__c.field-meta.xml)
const NOTE_LABEL = "Note"; // label read back from the org (Deputy_Name__c.field-meta.xml)
const TRAIL_TAB_LABEL = "Austritt-Uebergeben"; // the design's words: 'The tab "Austritt-Uebergeben"'

function shell(cmd: string): string {
  return execSync(cmd, {
    encoding: "utf-8",
    timeout: 180000,
    stdio: ["pipe", "pipe", "pipe"],
    env: { ...process.env, FORCE_COLOR: "0", NO_COLOR: "1" }
  });
}
function soql(q: string): any[] {
  const out = shell(
    `sf data query --query "${q}" --target-org Test-Org --json`
  );
  const clean = out.replace(/\u001b\[[0-9;]*[a-z]/gi, "");
  return JSON.parse(clean.slice(clean.indexOf("{"), clean.lastIndexOf("}") + 1))
    .result.records;
}
function createRec(object: string, values: string): string {
  const out = shell(
    `sf data create record -s ${object} -o Test-Org --json -v "${values}"`
  );
  const j = JSON.parse(out.slice(out.indexOf("{"), out.lastIndexOf("}") + 1));
  const id = j?.result?.id ?? j?.id;
  if (!id) throw new Error(`${object}-Create failed: ${out.slice(0, 300)}`);
  return String(id);
}

// Persons are read from the org, never hardcoded: dev orgs get recreated.
const users = soql("SELECT Id, Username, FirstName, LastName FROM User");
if (users.length < 2) {
  throw new Error(
    `SCRUM-483 E2E needs two real Users in Test-Org, found ${users.length}`
  );
}
const cliUserRaw = shell("sf org display --json");
const cliUserJson = JSON.parse(
  cliUserRaw.slice(cliUserRaw.indexOf("{"), cliUserRaw.lastIndexOf("}") + 1)
);
const cliUsername =
  cliUserJson.result?.user?.username ?? cliUserJson.result?.username;
const cliUser = users.find((u: any) => u.Username === cliUsername);
const otherUser = users.find((u: any) => u.Id !== cliUser?.Id);
if (!cliUser || !otherUser) {
  throw new Error(
    `SCRUM-483 E2E cannot resolve the session user "${cliUsername}" among the org's Users`
  );
}
const otherPersonName = `${otherUser.LastName} ${otherUser.FirstName}`;

let fallbackId = "";
let fallbackNoteBefore = "";
let fallbackUserBefore = "";
let fallbackModifiedBefore = "";
let trailId = "";
let trailOrgCount = 0;

test.beforeAll(() => {
  // Sweep the namespace first: a stale TEST row would make the count
  // assertions vacuous (0-row trap) and would keep an old value.
  for (const r of soql(
    `SELECT Id FROM SalesHandoverFallback__c WHERE Deputy_Name__c LIKE '${TAG}%'`
  )) {
    shell(
      `sf data delete record -s SalesHandoverFallback__c -o Test-Org -i ${r.Id} --json`
    );
  }
  for (const r of soql(
    `SELECT Id FROM SalesDepartureHandover__c WHERE Info__c LIKE '${TAG}%'`
  )) {
    shell(
      `sf data delete record -s SalesDepartureHandover__c -o Test-Org -i ${r.Id} --json`
    );
  }

  // The config row the sales office keeps: it holds the SUCCESSOR for the next
  // austritt. The flow never writes this object, so the row is a fixture.
  fallbackNoteBefore = `${TAG} config row`;
  fallbackId = createRec(
    "SalesHandoverFallback__c",
    `Deputy_Name__c='${fallbackNoteBefore}' Fallback_User__c=${cliUser.Id}`
  );
  const fb = soql(
    `SELECT Id, Deputy_Name__c, Fallback_User__c, LastModifiedDate FROM SalesHandoverFallback__c WHERE Deputy_Name__c = '${fallbackNoteBefore}'`
  );
  if (fb.length !== 1)
    throw new Error(
      `SCRUM-483 seed: the config row read back as ${fb.length} rows (need exactly 1)`
    );
  fallbackUserBefore = fb[0].Fallback_User__c;
  fallbackModifiedBefore = fb[0].LastModifiedDate;

  // A trail row so "one place" is measured on a row, not an empty tab. Both
  // persons are ACTIVE: the nightly scheduler only picks owners whose User
  // record is inactive or gone, so this pair can never be read as a handover
  // candidate by the real job.
  trailId = createRec(
    "SalesDepartureHandover__c",
    `Target_Rule__c=Fallback From_User__c=${cliUser.Id} To_User__c=${cliUser.Id} Status__c=Blocked ` +
      `Info__c='${TAG} trail' Accounts_Handed_Over__c=3 Open_Opportunities_Handed_Over__c=2 Closed_Opportunities_Kept__c=1`
  );
  const trail = soql(
    `SELECT Id, Info__c FROM SalesDepartureHandover__c WHERE Info__c = '${TAG} trail'`
  );
  if (trail.length !== 1)
    throw new Error(
      `SCRUM-483 seed: the trail row read back as ${trail.length} rows (need exactly 1)`
    );
  trailOrgCount = soql(`SELECT Id FROM SalesDepartureHandover__c`).length;
});

test.afterAll(() => {
  for (const r of soql(
    `SELECT Id FROM SalesHandoverFallback__c WHERE Deputy_Name__c LIKE '${TAG}%'`
  )) {
    shell(
      `sf data delete record -s SalesHandoverFallback__c -o Test-Org -i ${r.Id} --json`
    );
  }
  for (const r of soql(
    `SELECT Id FROM SalesDepartureHandover__c WHERE Info__c LIKE '${TAG}%'`
  )) {
    shell(
      `sf data delete record -s SalesDepartureHandover__c -o Test-Org -i ${r.Id} --json`
    );
  }
});

// ── AC3 — the Fallback-Config row: read, edited, saved, persisted ────────
test.describe("[SCRUM-483] AC3 — the Fallback-Config row in the record UI", () => {
  test("the session user reads the row, enters the successor, saves, and the value persists after reload", async ({
    page
  }) => {
    await openRecordDetails(
      page,
      `/lightning/r/SalesHandoverFallback__c/${fallbackId}/view`
    );
    // The row is reachable WITHOUT an IT role and its labels are German.
    // MEASURED 2026-11-28 (same session, probe of this very page): the Details
    // tab renders ONLY 'Fallback-Nr.', Owner, Created By, Last Modified By.
    // Neither SCRUM-483 field is on the record page, because the object has no
    // Layout: `Layout WHERE TableEnumOrId='SalesHandoverFallback__c'` -> 0 rows
    // in Test-Org, `force-app/main/default/layouts/` has none on the branch, and
    // no FlexiPage either. The house ships a .layout-meta.xml for exactly this
    // purpose (CustomerTransfer__c, Followup_Obligation__c, CaseRebuildRun__c).
    // So the two labels below are the story's promise, and their absence is the
    // finding — not a locator to work around.
    await expectFieldVisible(page, FALLBACK_LABEL);
    await expectFieldVisible(page, NOTE_LABEL);

    // Enter the successor through the Lookup picker and SAVE (AC3 says the
    // person can be entered AND saved).
    // MEASURED 2026-11-29 on this head: the Details section now shows BOTH
    // SCRUM-483 fields, so `getByLabel('Fallback-person', {exact:true})` matches
    // 2 nodes (the label AND the input) and the shared helper's
    // toHaveCount(1) guard cannot bind one. Scope instead to the field's own
    // Edit button + first labelled input; the SOQL read-back below is the
    // falsifier — a value landing in another field fails
    // `Fallback_User__c === otherUser.Id` and `Deputy_Name__c unchanged`.
    const fallbackEdit = page.getByRole('button', { name: `Edit ${FALLBACK_LABEL}` });
    await expect(fallbackEdit).toBeVisible({ timeout: 15000 });
    await fallbackEdit.click();
    await page.waitForTimeout(800);
    const input = page.getByLabel(FALLBACK_LABEL, { exact: true }).first();
    await expect(input).toBeVisible({ timeout: 15000 });
    // MEASURED 2026-11-29 on this head: the lookup field renders as
    // `<input readonly role="combobox" aria-haspopup="listbox"
    //  placeholder="Search People..." data-value="devops-agent">`, so
    // `locator.fill()` is refused ("element is not editable", 56 retries).
    // The lookup picker opens on CLICK, the query is typed with the keyboard.
    await input.click();
    await page.waitForTimeout(800);
    await page.keyboard.type(otherPersonName, { delay: 40 });
    await page.waitForTimeout(1500);
    const option = page.getByRole("option", {
      name: new RegExp(otherUser.LastName, "i")
    });
    await expect(option).toBeVisible({ timeout: 15000 });
    await option.click();
    await page.waitForTimeout(1000);
    await saveInlineEdit(page);
    await page.waitForTimeout(3000);

    // Persistence: a FULL reload, then the value is the successor — not the
    // seeded one, not empty.
    await page.reload({ waitUntil: "domcontentloaded", timeout: 60000 });
    await openRecordDetails(
      page,
      `/lightning/r/SalesHandoverFallback__c/${fallbackId}/view`
    );
    const snap = await page.locator("body").ariaSnapshot();
    expect(snap).toContain(
      `${FALLBACK_LABEL} ${otherPersonName}`.replace(/\s+/g, " ")
    );

    // And the org agrees. A value that only looks saved in the DOM but never
    // reaches the record would fail here.
    const after = soql(
      `SELECT Id, Deputy_Name__c, Fallback_User__c, LastModifiedDate FROM SalesHandoverFallback__c WHERE Deputy_Name__c = '${fallbackNoteBefore}'`
    );
    expect(after.length).toBe(1);
    expect(after[0].Fallback_User__c !== fallbackUserBefore).toBe(true);
    expect(after[0].Fallback_User__c).toBe(otherUser.Id);
    expect(new Date(after[0].LastModifiedDate).getTime()).toBeGreaterThan(
      new Date(fallbackModifiedBefore).getTime()
    );
    // The note (the reason the office gives for the row) is untouched.
    expect(after[0].Deputy_Name__c).toBe(fallbackNoteBefore);

    // The person the org now holds is the person the UI showed: read the name
    // back from the record, so a picker that offers a look-alike cannot pass.
    const persons = soql("SELECT Id, FirstName, LastName FROM User");
    const stored = persons.find((u: any) => u.Id === after[0].Fallback_User__c);
    expect(stored).toBeTruthy();
    expect(`${stored.LastName} ${stored.FirstName}`).toBe(otherPersonName);
    expect(page.getByText(NOTE_LABEL, { exact: false }).first()).toBeVisible({
      timeout: 10000
    });
  });
});

// ── AC8 — the trail tab: one place, rows readable ───────────────────────
test.describe("[SCRUM-483] AC8 — the trail is one place the successor can open", () => {
  test("the tab opens for the session user and the row shows German labels and the real persons", async ({
    page
  }) => {
    await page.goto(
      // MEASURED 2026-11-29: `?filterName=Recent` is the object's RECENT view and
      // ignores the deployed ListView — its header row is
      // `Row Number | Lauf-Nr. | Action` and its single data row carries only the
      // `HANDOVER-…` link, no person, no Status, no Info. The ListView the design
      // delivers is opened by name, so the AC8 measurement runs on that filter.
      `/lightning/o/SalesDepartureHandover__c/list?filterName=My_Handovers`,
      { waitUntil: "domcontentloaded", timeout: 60000 }
    );
    await page
      .locator("div.slds-global-header, one-appnav")
      .first()
      .waitFor({ state: "visible", timeout: 60000 });

    // The tab the office navigates by exists under the design's German label.
    await expectFieldVisible(page, TRAIL_TAB_LABEL);

    // MEASURED 2026-11-28, this session: the object's nav label is
    // 'Handover-Fallback-Responsibility' and the list renders DEFAULT columns.
    // Neither branch nor org carries a ListView for the object
    // (`ListView WHERE TableEnumOrId='SalesDepartureHandover__c'` -> 0 rows,
    // `force-app/main/default/listViews/` empty), and no Layout/FlexiPage exists
    // for either SCRUM-483 object either. So the German column labels the design
    // promises ("whom it was handed to, how many customers and open deals moved")
    // are not deliverable today — asserted below by requiring the row to carry
    // the persons and the state, which default columns cannot show.
    const rows = page.getByRole("row");
    let rowCount = 0;
    const deadline = Date.now() + 60000;
    while (rowCount <= 1 && Date.now() < deadline) {
      await page.waitForTimeout(5000);
      rowCount = await rows.count();
    }
    expect(rowCount).toBeGreaterThan(1);
    console.log(`AC8 measured: rows in DOM ${rowCount}, org holds ${trailOrgCount} trail rows`);

    // Row CONTENT. MEASURED 2026-11-29: neither `page.ariaSnapshot()` nor
    // `page.locator('body').ariaSnapshot()` carries the list rows (the returned
    // shell stops at the global header), so the row text is read from the
    // `row`-role elements themselves — inner_text AND aria_snapshot, capped at
    // 20 s each (house rule SCRUM-417: an unguarded shadow-root read hung >90 s).
    const rowTexts: string[] = [];
    for (let i = 0; i < rowCount; i++) {
      const row = rows.nth(i);
      const inner = (await row.innerText()).replace(/\s+/g, ' ');
      const snapRow = await Promise.race([
        row.ariaSnapshot(),
        new Promise<string>((_ , fail) => {
          setTimeout(() => fail(new Error('aria_snapshot >20s')), 20000);
        }),
      ]).catch(() => '');
      rowTexts.push(`${inner} || ${JSON.stringify(snapRow)}`);
    }
    console.log(`AC8 row texts: ${JSON.stringify(rowTexts)}`);
    const header = rowTexts[0];
    const dataRows = rowTexts.slice(1).join('\n');
    // German column labels — the org's field labels, read back with
    // `sf sobject describe -o Test-Org -s SalesDepartureHandover__c`:
    // From_User__c = "Gibt ab", To_User__c = "Uebernimmt",
    // Handed_Over_At__c = "Uebergab at", Accounts_Handed_Over__c =
    // "Customers uebergeben".
    expect(header).toContain('Gibt ab');
    expect(header).toContain('Uebernimmt');
    // The row itself: the person, the state, the fixture tag.
    expect(dataRows).toContain(String(cliUser.LastName));
    expect(dataRows).toContain('Blocked');
    expect(dataRows).toContain(TAG);
    // The list shows exactly what the org holds — a user-scoped filter or a
    // leaking foreign row reddens here (house pattern SCRUM-449 round 4).
    expect(rowCount).toBe(trailOrgCount + 1);
  });
});
