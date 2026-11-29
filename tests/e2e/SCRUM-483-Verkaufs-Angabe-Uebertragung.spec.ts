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
const FALLBACK_LABEL = "Fallback-person"; // org label, read back with `sf sobject describe -s SalesHandoverFallback__c -o Test-Org`
const NOTE_LABEL = "Note"; // org label of Deputy_Name__c, same read-back
// The Report of AC8's ordering half and the formula field its filter runs on —
// both read off the branch (reports/Sales/SCRUM483_Meine_Uebergabes.report-meta.xml
// <name> + <filter>, objects/SalesDepartureHandover__c/fields/
// Ist_Meine_Uebertragung__c.field-meta.xml <fullName>).
const REPORT_NAME = "SCRUM483_Meine_Uebergabes";
const MINE_FORMULA = "Ist_Meine_Uebertragung__c";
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

const SEED_NOW = new Date();
function isoDayAt(offset: number): string {
  const d = new Date(
    SEED_NOW.getFullYear(),
    SEED_NOW.getMonth(),
    SEED_NOW.getDate() + offset
  );
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(
    d.getDate()
  ).padStart(2, "0")}T10:00:00.000Z`;
}
// German date rendering helpers + the Report frame helpers are the house shape
// already proven in tests/e2e/SCRUM-467-offer-validity.spec.ts (AC9/AC10): the
// Report renders inside a cross-doc frame (lightningReportApp) as a real <table>,
// those tables have NO <tbody>, and the group cell carries the date PLUS drill-down
// text, so the date tokens are read out of EVERY cell in DOM order.
function isoToDe(v: any): string {
  const m = String(v ?? "").match(/(\d{4})-(\d{2})-(\d{2})/);
  return m ? `${m[3]}.${m[2]}.${m[1]}` : "";
}
function dateKeyOfDe(s: string): number {
  const m = s.match(/(\d{2})\.(\d{2})\.(\d{4})/);
  return m ? Number(m[3]) * 10000 + Number(m[2]) * 100 + Number(m[1]) : -1;
}
function distinctInOrder(arr: string[]): string[] {
  const out: string[] = [];
  for (const v of arr) if (v !== "" && !out.includes(v)) out.push(v);
  return out;
}
async function openReportFrame(page: any, reportName: string): Promise<any> {
  const recs = soql(`SELECT Id, Name FROM Report WHERE Name='${reportName}'`);
  expect(
    recs.length,
    `Report ${reportName} not deployed in Test-Org (measured via the Report table)`
  ).toBe(1);
  await page.goto(`/lightning/r/Report/${recs[0].Id}/view`, {
    waitUntil: "domcontentloaded",
    timeout: 60000
  });
  let frame: any = null;
  const deadline = Date.now() + 60000;
  while (!frame) {
    frame = page.frames().find((fr: any) => fr.url().includes("lightningReportApp"));
    if (!frame) {
      if (Date.now() > deadline)
        throw new Error("Report-Frame (lightningReportApp) not found");
      await page.waitForTimeout(1000);
    }
  }
  await frame.waitForLoadState("domcontentloaded").catch(() => {});
  await frame.waitForSelector("table", { state: "attached", timeout: 90000 });
  await page.waitForTimeout(1500);
  return frame;
}
async function reportTotalRecords(frame: any): Promise<number> {
  const text: string = await frame.locator("body").innerText().catch(() => "");
  const m = text.match(/Total Records\s*(\d+)/);
  if (!m)
    throw new Error(
      `"Total Records N" not in the report frame: ${text.slice(0, 500)}`
    );
  return parseInt(m[1], 10);
}
async function reportDataRows(frame: any): Promise<string[][]> {
  return await frame.evaluate(() => {
    const out: string[][] = [];
    document.querySelectorAll("table").forEach((t) => {
      t.querySelectorAll("tr").forEach((tr) => {
        const cells: string[] = [];
        tr.querySelectorAll("th,td").forEach((c) =>
          cells.push((c.textContent || "").replace(/\s+/g, " ").trim())
        );
        if (cells.length > 0) out.push(cells);
      });
    });
    return out;
  });
}

// Persons are read from the org, never hardcoded: dev orgs get recreated.
const users = soql("SELECT Id, Username, Name, FirstName, LastName FROM User");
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
if (!cliUser) {
  throw new Error(
    `SCRUM-483 E2E cannot resolve the session user "${cliUsername}" among the org's Users`
  );
}
// The Lookup picker offers candidates by the PREFIX of the User's NAME
// (Developer read-back 2026-11-29, `SELECT Id, Name, Username FROM User
// WHERE IsActive = true` -> 8 rows): besides the session user only
// `Meerwais Osmani` 005WU000017tBhRYAU can ever be offered. Choosing an
// arbitrary other User is what made the previous round search `/Osmani/i`
// — a string NO candidate starts with, so that round proved nothing.
const pickerCandidates = users.filter(
  (u: any) =>
    u.Id !== cliUser.Id && String(u.Name ?? "").startsWith("Meer")
);
expect(
  pickerCandidates.length,
  `AC3 needs a picker candidate whose Name starts with "Meer" besides the session user; found ${pickerCandidates.length} among ${users.length} Users`
).toBeGreaterThan(0);
const otherUser = pickerCandidates[0];
const pickerQuery = "Meer"; // a prefix the picker can actually resolve
const otherPersonName = String(otherUser.Name);

let fallbackId = "";
let fallbackNoteBefore = "";
let fallbackUserBefore = "";
let fallbackModifiedBefore = "";
let trailId = "";
let trailOrgCount = 0;
let trailDates: string[] = [];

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
  // TWO trail rows on TWO different days: AC8's ordering half ("newest entry
  // first", PO wording 2026-11-29 in SCRUM-483 comment 23921) is unmeasurable
  // on one row, and the Architect's read-back said the object holds 0 records
  // after the sweep (`SELECT COUNT() FROM SalesDepartureHandover__c` -> 0).
  // The dates are computed from the run time (house rule: never seed absolute
  // dates a derived flag or a constant count depends on), and read back below.
  const trailSpecs = [
    { info: `${TAG} trail old`, dayOffset: -2, accounts: 1, open: 0, kept: 4 },
    { info: `${TAG} trail new`, dayOffset: 0, accounts: 3, open: 2, kept: 1 }
  ];
  const trailIdsAll: string[] = [];
  for (const s of trailSpecs) {
    trailIdsAll.push(
      createRec(
        "SalesDepartureHandover__c",
        `Target_Rule__c=Fallback From_User__c=${cliUser.Id} To_User__c=${cliUser.Id} ` +
          `Status__c=Blocked Info__c='${s.info}' ` +
          `Handed_Over_At__c=${isoDayAt(s.dayOffset)} ` +
          `Accounts_Handed_Over__c=${s.accounts} ` +
          `Open_Opportunities_Handed_Over__c=${s.open} Closed_Opportunities_Kept__c=${s.kept}`
      )
    );
  }
  trailId = trailIdsAll[1];
  const trail = soql(
    `SELECT Id, Info__c, Handed_Over_At__c FROM SalesDepartureHandover__c WHERE Info__c LIKE '${TAG} trail%'`
  );
  if (trail.length !== 2)
    throw new Error(
      `SCRUM-483 seed: the trail rows read back as ${trail.length} (need exactly 2)`
    );
  trailDates = distinctInOrder(trail.map((r: any) => isoToDe(r.Handed_Over_At__c)));
  if (trailDates.length !== 2)
    throw new Error(
      `SCRUM-483 seed: the two trail rows must sit on different days, got days ${trailDates}`
    );
  trailOrgCount = soql(`SELECT Id FROM SalesDepartureHandover__c`).length;
  if (trailOrgCount < 2)
    throw new Error(
      `SCRUM-483 seed: the object holds ${trailOrgCount} rows, AC8 needs >= 2 seeded rows`
    );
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
    // The field already holds the seeded person, and typing into a
    // valued combobox replaces the text WITHOUT opening the picker
    // (probe-ac3-picker2.mjs this round: click + type -> options=0, data-value
    // stays "devops-agent"; click + Backspace + type -> options=2 with the
    // candidate's User Id in data-value). Clear the current value first.
    await page.keyboard.press("Backspace");
    await page.waitForTimeout(600);
    await page.keyboard.type(pickerQuery, { delay: 60 });
    await page.waitForTimeout(1800);
    // MEASURED 2026-11-29 with probe scripts/probe-ac3-picker.mjs: after the
    // click + typed query the picker opens a listbox ("Search Results") whose
    // candidates are role=option elements carrying the candidate's USER ID in
    // `data-value` (the offered option here held 005WU000017tBhRYAU); the first
    // option is the "Search Show more results" affordance, never a person.
    // A CSS locator on the attribute found nothing this round, so the options
    // are read through the role (as the probe did) and selected by data-value.
    console.log(
      `AC3 combobox at picker time: ${JSON.stringify(
        await input.evaluate((e) => ({
          tag: e.tagName,
          role: e.getAttribute("role"),
          dv: e.getAttribute("data-value"),
          popup: e.getAttribute("aria-haspopup")
        }))
      )}`
    );
    const opts = page.getByRole("option");
    const optCount = await opts.count();
    const optVals: string[] = [];
    if (optCount > 0)
      optVals.push(
        ...(await opts.evaluateAll(
          (els) => els.map((e) => e.getAttribute("data-value") ?? "?")
        ))
      );
    console.log(`AC3 picker: options ${optCount}, data-values ${JSON.stringify(optVals)}`);
    const pickIdx = optVals.indexOf(otherUser.Id);
    expect(
      optCount,
      `AC3: the Lookup picker offered ${optCount} options after querying "${pickerQuery}" for ${otherPersonName} (${otherUser.Id}) — an empty picker means the candidate is not offerable, see the measurement above`
    ).toBeGreaterThan(0);
    expect(
      pickIdx,
      `AC3: the picker offered ${optCount} options with data-values ${JSON.stringify(optVals)}; none is the candidate ${otherUser.Id} (${otherPersonName})`
    ).toBeGreaterThan(-1);
    const option = opts.nth(pickIdx);
    await option.click();
    await page.waitForTimeout(1000);
    expect(
      await input.getAttribute("data-value"),
      `picking the option left the picker on ${await input.getAttribute("data-value")} — expected the candidate ${otherPersonName} (a leftover "${pickerQuery}" or the seeded person means no candidate was picked)`
    ).toBe(otherPersonName);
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
    expect(
      snap,
      `post-reload snapshot lost the field ${FALLBACK_LABEL}`
    ).toContain(FALLBACK_LABEL);
    expect(
      snap,
      `post-reload snapshot does not show the stored successor ${otherPersonName}`
    ).toContain(otherPersonName);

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
    const persons = soql("SELECT Id, Name FROM User");
    const stored = persons.find(
      (u: any) => u.Id === after[0].Fallback_User__c
    );
    expect(
      stored,
      `AC3: Fallback_User__c now points to ${after[0].Fallback_User__c}, which is no User of this org`
    ).toBeTruthy();
    expect(
      String(stored.Name),
      `AC3: the saved Lookup must be the picker option ${otherPersonName}`
    ).toBe(otherPersonName);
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
    expect(dataRows).toContain("Blocked");
    expect(dataRows).toContain(TAG);
    // AC8 row 1 of 2 (the PO's split, 2026-11-29 comment 23921): BOTH seeded
    // rows must be on the list page, each with its own tag and its own day.
    for (const suffix of ["trail old", "trail new"])
      expect(
        dataRows,
        `AC8 list page must show the seeded row ${suffix}; the page has ${rowCount - 1} data rows`
      ).toContain(suffix);
    for (const d of trailDates)
      expect(
        dataRows,
        `AC8 list page lost the handover day ${d} of the seeded rows (days seeded: ${trailDates})`
      ).toContain(d);
    // The list shows exactly what the org holds — a user-scoped filter or a
    // leaking foreign row reddens here (house pattern SCRUM-449 round 4).
    expect(rowCount).toBe(trailOrgCount + 1);
  });

  // AC8 row 2 of 2 — the ordering half. The mechanism is the Report the
  // Architect's ADR-7 §7b names (a List View has no sort element here, and the
  // house pattern Ueberfaellige_Chancen has none either):
  // reports/Sales/SCRUM483_Meine_Uebergabes.report-meta.xml groups Down by
  // Handed_Over_At__c with dateGranularity Day and sortOrder Desc, filtered on
  // the formula field Ist_Meine_Uebertragung__c (formula `To_User__r.Id =
  // $User.Id`, read off the branch).
  test(
    "AC8 row 2 of 2: the Report lists my handovers newest first",
    async ({ page }) => {
      const mine = soql(
        `SELECT Id, Info__c, Handed_Over_At__c FROM SalesDepartureHandover__c WHERE ${MINE_FORMULA} = true`
      );
      expect(
        mine.length,
        `AC8 ordering needs >= 2 trail rows owned by the session user (${MINE_FORMULA} = true); the org holds ${mine.length}`
      ).toBeGreaterThanOrEqual(2);
      const expectedDays = distinctInOrder(
        mine.map((r: any) => isoToDe(r.Handed_Over_At__c))
      );
      expect(
        expectedDays.length,
        `AC8 ordering needs the owned rows on >= 2 different days, got ${expectedDays}`
      ).toBeGreaterThanOrEqual(2);
      const newestFirst = expectedDays
        .slice()
        .sort((a, b) => dateKeyOfDe(b) - dateKeyOfDe(a));

      const frame = await openReportFrame(page, REPORT_NAME);
      const total = await reportTotalRecords(frame);
      expect(
        total,
        `AC8 Report ${REPORT_NAME} reports ${total} records, the org holds ${mine.length} rows with ${MINE_FORMULA} = true`
      ).toBe(mine.length);

      const rows = await reportDataRows(frame);
      const dateTokens: string[] = [];
      for (const r of rows)
        for (const cell of r) {
          for (const m of cell.match(/(\d{2}\.\d{2}\.\d{4})/g) ?? [])
            dateTokens.push(m);
        }
      const groups = distinctInOrder(dateTokens);
      console.log(
        `AC8 Report ${REPORT_NAME}: Total Records ${total}, org rows ${mine.length}, day groups in DOM order ${groups}, days held by org ${expectedDays}, rows read ${rows.length}`
      );
      expect(
        groups.length,
        `AC8 Report shows ${groups.length} day groups (${groups}), the org holds ${expectedDays.length} (${expectedDays})`
      ).toBe(expectedDays.length);
      for (const d of expectedDays)
        expect(
          groups,
          `AC8 Report is missing the handover day ${d} the org holds`
        ).toContain(d);
      expect(
        groups[0],
        `AC8 "the newest entry is shown first": the Report's first day group is ${groups[0]}, the newest day the org holds is ${newestFirst[0]}`
      ).toBe(newestFirst[0]);
      expect(
        groups.join(" > "),
        `AC8 Report day order ${groups} vs newest-first ${newestFirst}`
      ).toBe(newestFirst.join(" > "));
      const reportText = rows.map((r) => r.join(" | ")).join("\n");
      for (const suffix of ["trail old", "trail new"])
        expect(
          reportText,
          `AC8 Report data rows are missing the seeded row ${suffix}`
        ).toContain(suffix);
    }
  );
});
