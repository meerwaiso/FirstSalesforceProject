import { test, expect, type Page, type Frame } from '@playwright/test';
import { execSync } from 'node:child_process';
import { writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

/**
 * [SCRUM-537] Campaign ROI — Tester-E2E (T5 Report + AC1/AC5 UI-Nachweis).
 *
 * AC6/T5 (Report): Fixtures mit 2026er StartDate erscheinen im Report,
 *   ROI-Sortierung absteigend am ZEILEN-ORDER belegt (zweite Fixture
 *   TEST-537-ROI-Low wird angelegt und danach wieder entfernt — Leak-Sweep),
 *   Kosten- und Won-Revenue-Spalten vorhanden, Total Records == SOQL-Ground-Truth,
 *   2019/2020-Bestandskampagnen excluded (Filter).
 * AC1/AC5 (UI): Die 7 neuen Felder sind auf dem Kampagnen-Record sichtbar,
 *   Werte stimmen mit SOQL ueberein; Ueber-Budget-Markierung "True" auf der
 *   Over-Budget-Kampagne, "False" auf der Fixture.
 *
 * DOM-Fakten (live geprobt 17.12.2026, tests/e2e/_probe537.spec.ts):
 * - Report-Frame lightningReportApp; Caption-Zeile = erste tbody tr mit th-Zellen;
 *   ROI-Caption lautet "ROI (%)Sorted by ROI (%), descendingDescendingCampaign.ROI__c ...".
 * - Data-Row: th=["1"], td=[Name, ROI, Budget, Kosten, Won-Revenue] (de-DE-Format).
 * - Kampagnen-Record: Tabs Related|Details|Activity; Details-Tab click; Controls
 *   malen ~6 s nach .slds-global-header; Read-only-Checkboxen rendern als Text
 *   "True"/"False" direkt nach dem Label ("Ueber Budget | False | Ueber Budget").
 * - Report direct URL (/lightning/r/Report/<id>/view) funktioniert unabhaengig
 *   der Ordner-Sichtbarkeit (alle Ordner Hidden = Org-Schritt S2/S3, Carry-over).
 */

const REPORT_ID = '00OWU00000SHx0L2AT';
const FIXTURE_NAME = 'V537 ROI Fixture'; // Developer-Fixture, Go-Live-Garantie >=1 Zeile
const TEST_FIXTURE = 'TEST-537-ROI-Low'; // eigene temporäre Sort-Fixture

/* ------------------------------ sf-CLI-Helfer ----------------------------- */

function sfJson(command: string): any {
  const out = execSync(command, {
    encoding: 'utf-8',
    timeout: 120000,
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
    maxBuffer: 16 * 1024 * 1024,
  });
  const clean = out.replace(/\uFEFF/g, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 200)}`);
  return JSON.parse(clean.slice(start, end + 1));
}

/** SOQL → records[] (Query ist bereits shell-escaped, Single-Quotes innen). */
function soql(q: string): any[] {
  const doc = sfJson(`sf data query -q "${q.replace(/"/g, '\\"')}" --target-org Test-Org --json`);
  return doc.result?.records ?? [];
}

/** Apex-Datei ausführen (Fixture-Seed/Cleanup — --values kann keine Leerzeichen). */
function runApex(apex: string): void {
  const file = join(tmpdir(), `scr537-${Date.now()}.apex`);
  writeFileSync(file, apex, 'utf-8');
  try {
    execSync(`sf apex run --file "${file}" --target-org Test-Org`, {
      encoding: 'utf-8',
      timeout: 180000,
      env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
    });
  } finally {
    try { rmSync(file); } catch { /* ignore */ }
  }
}

/* ------------------------- Fixture-Seed / Cleanup ------------------------- */

function sweepTestFixtures(): void {
  // Leak-Sweep: ueberlebende TEST-537-Fixtures vorher entfernen (SCRUM-497-Lehre).
  runApex(`
List<Campaign> old = [SELECT Id FROM Campaign WHERE Name LIKE 'TEST-537%'];
if (!old.isEmpty()) { delete old; }
`);
}

function seedSortFixture(): void {
  // Zweite 2026-Fixture mit niedrigerem ROI (-50 vs 150) fuer den Sort-Nachweis.
  // Won-Revenue__c wird hier bewusst manuell gesetzt (temporaere Testdaten,
  // nach dem Lauf geloescht) — kein Deal-Link noetig, kein Rollup-Trigger.
  runApex(`
insert new Campaign(
    Name = '${TEST_FIXTURE}',
    StartDate = Date.newInstance(2026, 2, 1),
    Planned_Budget__c = 5000,
    Actual_Costs__c = 4000,
    Won_Revenue__c = 2000,
    OwnerId = '005WU000017tEKLYA2'
);
`);
}

/* --------------------------- Report-Frame-Helfer -------------------------- */

async function openReportFrame(page: Page): Promise<Frame> {
  await page.goto(`/lightning/r/Report/${REPORT_ID}/view`, {
    waitUntil: 'domcontentloaded',
    timeout: 60000,
  });
  let frame: Frame | undefined;
  const deadline = Date.now() + 60000;
  for (;;) {
    frame = page.frames().find((fr) => fr.url().includes('lightningReportApp'));
    if (frame) break;
    if (Date.now() > deadline) throw new Error('Report-Frame (lightningReportApp) nicht aufgetaucht');
    await page.waitForTimeout(500);
  }
  await frame.waitForLoadState('domcontentloaded').catch(() => {});
  await frame.locator('table tbody tr').first().waitFor({ timeout: 45000 });
  return frame;
}

/** "Total Records N" — stabil erst nach zwei gleichen Reads 4 s apart (SCRUM-529-Lehre). */
async function stableTotalRecords(frame: Frame): Promise<number> {
  const read = async (): Promise<number> => {
    const text: string = await frame.locator('body').innerText().catch(() => '');
    const m = text.match(/Total Records\s*(\d+)/);
    if (!m) throw new Error(`"Total Records N" nicht im Report-Frame: ${text.slice(0, 400)}`);
    return parseInt(m[1], 10);
  };
  const first = await read();
  await frame.page().waitForTimeout(4000);
  const second = await read();
  expect(second, 'Total Records instabil — Report laeuft noch').toBe(first);
  return second;
}

/* ================================ AC6 / T5 ================================ */

test.describe('[SCRUM-537] AC6/T5 — ROI-Ranking-Report (UI)', () => {
  test.beforeAll(() => {
    sweepTestFixtures();
    seedSortFixture();
  });

  test.afterAll(() => {
    sweepTestFixtures();
    // Sweep-Verifikation: keine TEST-537-Kampagne darf uebrig bleiben.
    const left = soql(`SELECT Id FROM Campaign WHERE Name LIKE 'TEST-537%'`);
    expect(left.length, `Leak: ${left.length} TEST-537-Fixture(s) verblieben`).toBe(0);
  });

  test('AC6: Report listet 2026-Kampagnen, ROI absteigend, mit Kosten- und Won-Revenue-Spalten', async ({ page }) => {
    // Ground Truth zur Testzeit — nichts hardcodiert (Haus-Pattern SCRUM-428).
    const window = soql(
      `SELECT Name, ROI__c FROM Campaign WHERE StartDate >= 2026-01-01 AND StartDate < 2027-01-01`
    );
    const expectedNames = window.map((r) => String(r.Name));
    expect(
      expectedNames.length,
      'Ground-Truth-Fenster 2026 leer — AC waere ungetestet (Zero-Record-Regel)'
    ).toBeGreaterThanOrEqual(2); // V537 + TEST-537-ROI-Low

    const frame = await openReportFrame(page);

    // Total Records == SOQL-Zaehler im Jahresfenster (2019/2020 excluded = Filter wirksam).
    const uiTotal = await stableTotalRecords(frame);
    expect(uiTotal, `Report Total=${uiTotal} != SOQL ${expectedNames.length} Kampagnen im Jahresfenster`).toBe(expectedNames.length);

    // Caption-Zeile (erste tbody tr, th-Zellen): Sortier-Nachweis + Spalten.
    const captionThs = (await frame.locator('table tbody tr').first().locator('th').allTextContents()).join(' ');
    expect(captionThs).toMatch(/Sorted by ROI \(%\), descending|Sortiert nach ROI \(%\), absteigend/i);
    for (const col of ['Campaign Name', 'ROI (%)', 'Geplantes Budget', 'IST-Kosten', 'Won-Revenue']) {
      expect(captionThs, `Spalte "${col}" fehlt in der Caption`).toContain(col);
    }

    // Data-Zeilen: Name-Reihenfolge == SOQL-ROI-absteigend-Ordnung.
    const rows = frame.locator('table tbody tr');
    const rowCount = await rows.count();
    const names: string[] = [];
    const fixtureCells: string[] = [];
    for (let i = 1; i < rowCount; i++) {
      const tds = (await rows.nth(i).locator('td').allTextContents()).map((s) => s.trim());
      if (tds.length === 0) continue;
      names.push(tds[0]);
      if (tds[0] === FIXTURE_NAME) fixtureCells.push(...tds);
    }
    expect(names.length, 'Rendered Data-Zeilen != Total Records').toBe(expectedNames.length);
    // ROI-descending: die SOQL-Ordnung (ROI__c DESC) muss der UI-Reihenfolge entsprechen.
    const soqlOrdered = soql(
      `SELECT Name FROM Campaign WHERE StartDate >= 2026-01-01 AND StartDate < 2027-01-01 ORDER BY ROI__c DESC`
    ).map((r) => String(r.Name));
    expect(names, `UI-Reihenfolge ${JSON.stringify(names)} != ROI-desc ${JSON.stringify(soqlOrdered)}`).toEqual(soqlOrdered);

    // Werte der V537-Zeile: ROI 150 / Budget 10.000 / Kosten 8.000 / Won 20.000 (de-DE-Format).
    expect(fixtureCells.length, `Zeile "${FIXTURE_NAME}" im Report nicht gefunden`).toBe(5);
    expect(fixtureCells[1]).toContain('150');
    expect(fixtureCells[2]).toContain('10.000');
    expect(fixtureCells[3]).toContain('8.000');
    expect(fixtureCells[4]).toContain('20.000');

    test.info().annotations.push({
      type: 'observed',
      description: `AC6: Total=${uiTotal}, Reihenfolge=${JSON.stringify(names)}, V537-Zelle=${JSON.stringify(fixtureCells)}`,
    });
  });
});

/* ============================ AC1 / AC5 (UI) ============================= */

async function openCampaignDetails(page: Page, cid: string): Promise<string> {
  await page.goto(`/lightning/r/Campaign/${cid}/view`, {
    waitUntil: 'domcontentloaded',
    timeout: 60000,
  });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.waitForTimeout(6000); // Controls malen ~6 s nach dem Header (geprobt)
  const details = page.getByRole('tab', { name: /Details|Einzelheiten/ }).first();
  await details.click();
  await page.waitForTimeout(2500);
  // Polling statt Einmablesung: Labels+Werte kochen nach dem Tab-Click noch nach.
  await expect
    .poll(async () => (await page.evaluate(() => document.body.innerText)).includes('ROI (%)'), {
      timeout: 20000,
      message: 'ROI (%) nicht im Details-Body — Feld fehlt im Layout?',
    })
    .toBe(true);
  const body = await page.evaluate(() => document.body.innerText);
  return body.replace(/\s+/g, ' ');
}

test.describe('[SCRUM-537] AC1/AC5 — Kampagnen-Record: 7 Felder sichtbar, Ueber-Budget-Markierung', () => {
  test('AC1/AC5a: Fixture-Record zeigt alle 7 Felder mit SOQL-Werten; Ueber-Budget=False', async ({ page }) => {
    const rec = soql(
      `SELECT Id, Leads_Sourced__c, Converted_Leads__c, Won_Revenue__c, Planned_Budget__c, Actual_Costs__c, ROI__c, Over_Budget__c FROM Campaign WHERE Name='${FIXTURE_NAME}' ORDER BY CreatedDate DESC LIMIT 1`
    )[0];
    expect(rec, `Fixture "${FIXTURE_NAME}" nicht in der Org`).toBeTruthy();
    const cid = rec.Id;

    const text = await openCampaignDetails(page, cid);

    for (const label of ['Leads aus Kampagne', 'Davon Kunden', 'Won-Revenue', 'Geplantes Budget', 'IST-Kosten', 'ROI (%)']) {
      expect(text, `Label "${label}" nicht im Details-Body`).toContain(label);
    }
    // Ueber-Budget-Label + Wert False (Read-only-Checkbox rendert als Text, geprobt).
    expect(text).toMatch(/Über Budget\s*\|?\s*False/);
    // Werte aus SOQL in de-DE-Format:
    expect(text).toMatch(new RegExp(`Leads aus Kampagne\\s*\\|?\\s*${rec.Leads_Sourced__c}`));
    expect(text).toMatch(new RegExp(`Davon Kunden\\s*\\|?\\s*${rec.Converted_Leads__c}`));
    expect(text).toContain('20.000'); // Won-Revenue 20000
    expect(text).toContain('10.000'); // Geplantes Budget 10000
    expect(text).toContain('8.000'); // IST-Kosten 8000
    expect(text).toMatch(/ROI \(%\)\s*\|?\s*150/);

    test.info().annotations.push({
      type: 'observed',
      description: `AC1: 7 Felder im Details-Body, Werte SOQL=deckend (Won 20000, Budget 10000, Kosten 8000, ROI 150, UeberBudget=False)`,
    });
  });

  test('AC5b: Over-Budget-Kampagne zeigt sichtbare Markierung "Ueber Budget True" + Owner-Task im Activity-Bereich', async ({ page }) => {
    const rec = soql(
      `SELECT Id, Name, OwnerId FROM Campaign WHERE Over_Budget__c=true LIMIT 1`
    )[0];
    expect(rec, 'Keine over-budget-Kampagne in der Org — AC5 waere ungetestet').toBeTruthy();

    const text = await openCampaignDetails(page, rec.Id);
    // Sichtbare Markierung (Read-only-Checkbox als Text, geprobt: "Ueber Budget | True | Ueber Budget").
    expect(text).toMatch(/Über Budget\s*\|?\s*True/);

    // Owner-Benachrichtigung: Task "Kampagne über Budget: <Name>" vom Kampagnen-Owner.
    const tasks = soql(
      `SELECT Id, Subject, Priority, Status, OwnerId FROM Task WHERE WhatId='${rec.Id}' AND Subject LIKE 'Kampagne über Budget%'`
    );
    expect(tasks.length, `Kein Owner-Task zur over-budget-Kampagne ${rec.Name}`).toBeGreaterThanOrEqual(1);
    expect(tasks[0].OwnerId, 'Task geht nicht an den Kampagnen-Owner').toBe(rec.OwnerId);
    expect(tasks[0].Priority).toBe('High');

    test.info().annotations.push({
      type: 'observed',
      description: `AC5: Ueber-Budget-Markierung=True sichtbar; Task ${tasks[0].Id} (${tasks[0].Priority}, Owner=${rec.OwnerId})`,
    });
  });
});

/* ========================= AC4 / AC8a (UI) ========================= */

test.describe('[SCRUM-537] AC4/AC8a — Kosten-Edit im UI aktualisiert ROI (Formel) live', () => {
  test.beforeAll(() => {
    sweepTestFixtures();
    seedSortFixture();
  });

  test.afterAll(() => {
    sweepTestFixtures();
    const left = soql(`SELECT Id FROM Campaign WHERE Name LIKE 'TEST-537%'`);
    expect(left.length, `Leak: ${left.length} TEST-537-Fixture(s) verblieben`).toBe(0);
  });

  test('AC4/AC8a: Marketing-User editiert IST-Kosten (4000→4500); ROI rechnet auf -55,6; Reload haelt den Wert', async ({ page }) => {
    test.setTimeout(150000); // Lazy-Grid + 6 s Control-Paint (SCRUM-506-Lektion)
    const cid = soql(
      `SELECT Id FROM Campaign WHERE Name='${TEST_FIXTURE}' ORDER BY CreatedDate DESC LIMIT 1`
    )[0].Id;
    expect(cid, `Fixture ${TEST_FIXTURE} fehlt`).toBeTruthy();

    // Record erst oeffnen (Run 1 rot: Test-Page stand auf about:blank — Navigation fehlt).
    await openCampaignDetails(page, cid);

    // Locators verifiziert per Probe 17.12.2026 (_probe537e, Test-Org):
    // "Edit IST-Kosten" oeffnet die ganze Sektion im Edit-Modus;
    // input[name="Actual_Costs__c"] (role=spinbutton, Wert "4000") sichtbar;
    // Footer-Buttons Save + Cancel (NIEMALS "Save & New" in dieser Org).
    const editBtn = page.getByRole('button', { name: 'Edit IST-Kosten' });
    await expect(editBtn, 'Edit-Button IST-Kosten nicht sichtbar — Marketing-PS/FLS fehlt?').toBeVisible({ timeout: 15000 });
    await editBtn.click();
    const input = page.locator('input[name="Actual_Costs__c"]:visible').first();
    await expect(input, 'Eingabefeld Actual_Costs__c im Edit-Modus nicht sichtbar').toBeVisible({ timeout: 15000 });
    await input.fill('4500');
    const save = page.getByRole('button', { name: /^Save$/ });
    await expect(save, 'Save-Button nicht sichtbar').toBeVisible({ timeout: 15000 }); // Polling — isVisible() pollt nicht (506)
    await save.click();
    await page.waitForTimeout(3000);

    // Reload = Persistenz nach Reload (Definition of Done) + Formel-Neuberechnung AC4.
    const text = await openCampaignDetails(page, cid);
    expect(text, 'IST-Kosten nach Save+Reload nicht 4.500 €').toMatch(/IST-Kosten\s*\|?\s*4\.500\s*€/);
    // ROI = (2000 − 4500) / 4500 × 100 = −55,6 (Formel-Feld, Plattform-recalc)
    expect(text, 'ROI (%) nicht auf -55,6 neu berechnet').toMatch(/ROI \(%\)\s*\|?\s*-55,6/);
    // 4500 < Budget 5000: keine Over-Budget-Markierung (kein Uebergang, kein Task)
    expect(text).toMatch(/Über Budget\s*\|?\s*False/);

    test.info().annotations.push({
      type: 'observed',
      description: 'AC4/AC8a: UI-Kosten-Edit 4000→4500, ROI=-55,6 nach Save+Reload, Ueber-Budget=False (unter Budget)',
    });

    // Zuruecksetzen (Sweep loescht die Fixture trotzdem — Org sauber halten)
    await page.goto(`/lightning/r/Campaign/${cid}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.waitForTimeout(6000);
    await page.getByRole('tab', { name: /Details|Einzelheiten/ }).first().click();
    await page.waitForTimeout(2000);
    await page.getByRole('button', { name: 'Edit IST-Kosten' }).click();
    await page.waitForTimeout(1500);
    await page.locator('input[name="Actual_Costs__c"]:visible').first().fill('4000');
    await page.getByRole('button', { name: /^Save$/ }).click();
    await page.waitForTimeout(2000);
  });
});

/* ====================== Carry-over: Ordner-Sichtbarkeit ==================== */

test.describe('[SCRUM-537] Carry-over — Report und Marketing-Ordner aus der UI erreichbar', () => {
  test('Beobachtung: Reports-Home listet den Report; Marketing-Ordner in der Ordnerliste', async ({ page }) => {
    test.setTimeout(120000);
    // Verifiziert per Probe 17.12.2026 (_probe537f/g/h): Reports-Home liegt unter
    // /lightning/o/Report/home (App-Launcher-Kachel "Reports"); die REPORTS-Views
    // listen den SCRUM537-Report (Ordner-Spalte "Marketing"), die View "All Folders"
    // listet den Ordner-Eintrag "Marketing devops-agent 15.12.2026".
    await page.goto('/lightning/o/Report/home', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header').first().waitFor({ timeout: 60000 });
    await page.waitForTimeout(8000); // Liste rendert lazy
    let body = (await page.evaluate(() => document.body.innerText)).replace(/\s+/g, ' ');
    expect(body, 'SCRUM537-Report nicht im Reports-Home gelistet').toContain('SCRUM537_Kampagnen_ROI_Ranking');

    const allFolders = page.getByRole('tab', { name: 'All Folders' }).first();
    await expect(allFolders, 'All-Folders-Tab nicht sichtbar').toBeVisible({ timeout: 15000 });
    await allFolders.click();
    await page.waitForTimeout(6000);
    body = (await page.evaluate(() => document.body.innerText)).replace(/\s+/g, ' ');
    const folderVisible = /Marketing devops-agent/.test(body);
    console.log(`[SCRUM-537] Ordner-Check: Marketing-Ordner in All-Folders-Liste sichtbar=${folderVisible}`);
    expect(folderVisible, 'Marketing-Ordner fehlt in der All-Folders-Liste — Org-Schritt-Luecke').toBe(true);

    test.info().annotations.push({
      type: 'beobachtung',
      description: `Ordner-Sharing-Check (Architect-Carry-over): Reports-Home listet den SCRUM537-Report (Ordner-Spalte Marketing); Marketing-Ordner fuer den E2E-User (Creator) in All-Folders sichtbar=${folderVisible}. Die Freigabe des Ordners fuer das Marketing-Management-Publikum (fremde User) ist ohne lizenzierten Zweituser (2/2 Lizenzen bei Admins) nicht ueberpruefbar und bleibt Org-Schritt-Hinweis fuer S2/S3 (UI-Dialog), besonders beim Prod-Release.`,
    });
  });
});