import { test, expect, Page } from '@playwright/test';
import { execSync } from 'child_process';

/**
 * SCRUM-561 — Gutmachungs-Geste (Goodwill): E2E-Verifikation in Test-Org.
 *
 * UI-Abdeckung hier:
 *  - AC1: Geste-Record-Page zeigt die Erfassungsfelder (Geste-Typ, Wert, Grund,
 *    Zusagedatum, Status) + Account-Related-List "Gutmachungs-Gesten" auf der
 *    Kunden-Seite (Sichtbarkeit fuer alle mit Kundenzugriff, OWD ReadWrite).
 *  - AC2/AC3/AC4 (live-Trigger): Seed-Readback (beforeAll) + Status-Werte auf
 *    der Record-Page: Alpha 50 EUR -> 'Zugesagt' (AC2), Beta 150 EUR ->
 *    'Freigabe ausstehend' (AC3), Gamma Klein 30 EUR bei Summe 600 ->
 *    'Freigabe ausstehend' (AC4).
 *  - AC5: Beta-Geste per Inline-Edit ablehnen (Status 'Abgelehnt' +
 *    Ablehnungsgrund), Speichern, Read-back: Grund + Freigeber/Freigabedatum
 *    gesetzt; Grund auf der Record-Page lesbar.
 *  - AC6: Alpha-Geste (Zugesagt) per Inline-Edit auf 'Erledigt' setzen ->
 *    Erledigungsdatum = heute auf der Record-Page + SOQL-Readback.
 *  - AC7: ListView SCRUM561_Ueberfaellig rendert die ueberfaellige Delta-Geste;
 *    Reminder-Batch live ausgefuehert -> FeedItem an Owner mit Marker.
 *  - AC8: Report SCRUM561_Goodwill_Monatsuebersicht (Id 00OWU00000SOTtZ2AX,
 *    via Global-Search-Sonde ermittelt) im lightningReportApp-Frame:
 *    Total Records == SOQL-Zaehler (CreatedDate = THIS_MONTH), Grund-Gruppe
 *    der Fixtures sichtbar, Stabilitaet zwei Lesen 4 s auseinander (Haus 529).
 *
 * NICHT per UI pruefbar in Test-Org (dokumentiert, Haus 445/ADR-4):
 *  - AC9 Vertrieb-nur-lesend + Guard c0 'fremder User': nur 2 Lizenzen, beide
 *    User tragen alle 4 PS, nur devops-agent-Session verfuegbar. Nachweis =
 *    Apex-runAs-Negativtests (SCRUM561GoodwillFlsTest.read_ps_vertrieb_nur_lesend,
 *    SCRUM561GoodwillTest.guard_fremde_geste_unveraenderlich inkl. c0-Block) —
 *    eigener Lauf 24.12.: 15/15 passed.
 *
 * Fixtures: tests/e2e/scr561-e2e-seed.apex (Prefix TEST-561-E2E-<stamp>).
 * Cleanup: scr561-e2e-clean.apex (afterAll, Kinder vor Eltern + FeedItems).
 *
 * Auth: frontdoor.jsp-Exchange in globalSetup (tests/e2e/auth.setup.ts),
 * storageState — KEIN Login-Formular-Fill, KEIN sid-Cookie (Pflicht-Regel).
 * Kein networkidle auf Lightning (verboten) — domcontentloaded + Pollen.
 */

const ORG = 'Test-Org';
const REPORT_ID = '00OWU00000SOTtZ2AX'; // SCRUM561_Goodwill_Monatsuebersicht (Test-Org)
const SEED_FILE = 'tests/e2e/scr561-e2e-seed.apex';
const BATCH_FILE = 'tests/e2e/scr561-e2e-batch.apex';
const CLEAN_FILE = 'tests/e2e/scr561-e2e-clean.apex';

function shellJson(out: string): any {
  const clean = out.replace(/\uFEFF/g, '').replace(/\u001b\[[0-9;]*[A-Za-z]/g, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 200)}`);
  return JSON.parse(clean.slice(start, end + 1));
}

function rawOut(command: string): string {
  return execSync(command, {
    encoding: 'utf-8', timeout: 120000, stdio: ['pipe', 'pipe', 'pipe'],
    maxBuffer: 16 * 1024 * 1024,
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}

function soqlCount(q: string): number {
  const doc = shellJson(rawOut(`sf data query -q ${JSON.stringify(q)} --target-org ${ORG} --json`));
  return doc.result?.totalSize ?? 0;
}

/* --------------------------------- Fixtures ---------------------------------- */

interface Fixtures {
  pre: string;
  alphaGeste: string; alphaName: string; alphaAccount: string;
  betaGeste: string; betaName: string;
  gammaKlein: string;
  deltaGeste: string; deltaName: string; deltaAccount: string;
  owner: string;
}
let fx: Fixtures;

test.beforeAll(() => {
  const out = rawOut(`sf apex run --file ${SEED_FILE} --target-org ${ORG}`);
  // NICHT auf Kommentar-Zeilen im Seed-File matchen — nur die echte
  // USER_DEBUG-Zeile mit den Ids (Haus 560).
  // Capture-Gruppen: 1 pre, 2 alphaGeste, 3 alphaName, 4 alphaStatus,
  // 5 alphaAccount, 6 betaGeste, 7 betaName, 8 betaStatus, 9 gammaKlein,
  // 10 gammaStatus, 11 deltaGeste, 12 deltaName, 13 deltaStatus,
  // 14 deltaUeberfaellig, 15 deltaAccount, 16 owner
  // ACHTUNG: 'Freigabe ausstehend' enthaelt ein Leerzeichen — (\S+) matcht
  // nur 'Freigabe' und wirft das Segment danach aus dem Takt. Statuswerte
  // deshalb explizit (Picklist-Werte aus der Feld-Metadaten).
  const m = out.match(/DEBUG\|SCR561-E2E-SEEDED pre=(TEST-\S+)\s+alphaGeste=(a0l\S+) alphaName=(\S+) alphaStatus=(Zugesagt|Freigabe ausstehend|Abgelehnt|Erledigt)\s+alphaAccount=(001\S+)\s+betaGeste=(a0l\S+) betaName=(\S+) betaStatus=(Zugesagt|Freigabe ausstehend|Abgelehnt|Erledigt)\s+gammaKlein=(a0l\S+) gammaStatus=(Zugesagt|Freigabe ausstehend|Abgelehnt|Erledigt)\s+deltaGeste=(a0l\S+) deltaName=(\S+) deltaStatus=(Zugesagt|Freigabe ausstehend|Abgelehnt|Erledigt) deltaUeberfaellig=(true|false)\s+deltaAccount=(001\S+)\s+owner=(005\S+)/);
  if (!m) throw new Error(`Seed-Readback nicht gefunden. Output: ${out.slice(-800)}`);
  fx = {
    pre: m[1],
    alphaGeste: m[2], alphaName: m[3], alphaAccount: m[5],
    betaGeste: m[6], betaName: m[7],
    gammaKlein: m[9],
    deltaGeste: m[11], deltaName: m[12], deltaAccount: m[15],
    owner: m[16],
  };
  // Live-Trigger-Verhalten (nicht nur Test-Kontext) — Preflight nach Haus 467:
  // alle Luecken in EINEM Lauf melden.
  expect(m[4], 'AC2 live: 50 EUR ohne Freigabe-Pflicht muss Zugesagt sein').toBe('Zugesagt');
  expect(m[8], 'AC3 live: 150 EUR muss Freigabe ausstehend sein').toBe('Freigabe ausstehend');
  expect(m[10], 'AC4 live: Kleinbetrag bei Summe >500 muss ausstehend sein').toBe('Freigabe ausstehend');
  expect(m[13], 'AC7 live: Delta-Geste muss Zugesagt sein').toBe('Zugesagt');
  expect(m[14], 'AC7 live: Formula Ist_Ueberfaellig muss TRUE sein').toBe('true');
});

test.afterAll(() => {
  try {
    rawOut(`sf apex run --file ${CLEAN_FILE} --target-org ${ORG}`);
    const restG = soqlCount(`SELECT COUNT() FROM Goodwill_Geste__c WHERE Account__r.Name LIKE 'TEST-561-E2E%'`);
    const restA = soqlCount(`SELECT COUNT() FROM Account WHERE Name LIKE 'TEST-561-E2E%'`);
    console.log(`SCR561-E2E-AFTERCLEAN rest-gesten=${restG} rest-accounts=${restA}`);
    expect(restG, 'afterAll-Sweep laesst E2E-Gesten zurueck').toBe(0);
    expect(restA, 'afterAll-Sweep laesst E2E-Accounts zurueck').toBe(0);
  } catch (e) {
    console.log('afterAll-Cleanup fehlgeschlagen (manuell sweepen!): ' + String(e).slice(0, 300));
  }
});

/* ------------------------------ Record-Page Holes ---------------------------- */

/**
 * In-app Guidance-Dialog wegklicken (Haus 515/538): der Titel ist NICHT fix
 * ("Try the new Salesforce Setup" ODER "Try the new Field Service Setup"),
 * also breiter Matcher; vor JEDEM Klick auf Record-Page-Buttons aufrufen —
 * ein offenes Backdrop faengt jeden Pointer-Event ab.
 */
async function dismissGuidance(page: Page): Promise<void> {
  const dlg = page.getByRole('dialog', { name: /Try the new/i });
  if (await dlg.count() === 0) return;
  const dismiss = dlg.getByRole('button', { name: /Dismiss|Schlie?ßen|Close/i }).first();
  if (await dismiss.count() > 0) {
    await dismiss.click().catch(() => {});
  } else {
    await page.keyboard.press('Escape').catch(() => {});
  }
  await page.waitForTimeout(800);
}

/** Record-Page oeffnen, Shell abwarten, Details-Tab aktivieren (Haus 4b/560). */
async function openRecordDetails(page: Page, objectName: string, recordId: string): Promise<void> {
  await page.goto(`/lightning/r/${objectName}/${recordId}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  await dismissGuidance(page);
  const details = page.getByRole('tab', { name: 'Details' });
  await details.waitFor({ state: 'visible', timeout: 30000 });
  await dismissGuidance(page);
  await details.click();
  await page.waitForTimeout(2500);
  await dismissGuidance(page);
}

/** Page-Aria-Snapshot pollen, bis ein Needle auftaucht (Haus 4b2/546). */
async function snapshotUntil(page: Page, needle: RegExp, budgetMs = 30000): Promise<string> {
  const deadline = Date.now() + budgetMs;
  let snap = '';
  for (;;) {
    snap = await page.ariaSnapshot();
    if (needle.test(snap)) return snap;
    if (Date.now() > deadline) {
      throw new Error(`Aria-Snapshot enthaelt nach ${budgetMs / 1000}s nicht ${needle}`);
    }
    await page.waitForTimeout(1500);
  }
}

/**
 * Inline-Edit: Picklist-Waehler oeffnen und Option waehlen (Haus 430:
 * Picklist rendert BUTTON[role=combobox] + verstecktes DIV[role=listbox],
 * beide mit Feld-label -> getByLabel.count() == 2, nth(0) = der Button).
 */
async function pickPicklistOption(page: Page, fieldLabel: string, option: string): Promise<void> {
  const combobox = page.getByLabel(fieldLabel, { exact: true }).nth(0);
  await expect(combobox, `Picklist "${fieldLabel}" nicht lokalisiert`).toBeVisible({ timeout: 15000 });
  await combobox.click();
  const opt = page.getByRole('option', { name: option, exact: true });
  await opt.waitFor({ state: 'visible', timeout: 10000 });
  await opt.click();
}

/** Inline-Edit speichern — polling-Visible statt isVisible() (Haus 506). */
async function saveEdit(page: Page): Promise<void> {
  const save = page.getByRole('button', { name: 'Save', exact: true });
  await expect(save, 'Save-Button nach Inline-Edit nicht sichtbar').toBeVisible({ timeout: 15000 });
  await save.click();
  await page.waitForTimeout(2500);
}

/**
 * Feld per Inline-Edit befuellen. Zwei Modi (Haus 506/515):
 *  - Die Section ist schon im Edit-Modus (nach einem vorherigen
 *    "Edit <Feld>"-Klick): der Input ist direkt sichtbar -> fill.
 *  - Sonst zuerst den "Edit <Feld>"-Button klicken, dann fill.
 */
async function editTextField(page: Page, fieldLabel: string, value: string): Promise<void> {
  const input = page.getByLabel(fieldLabel, { exact: true });
  const alreadyEditing = (await input.count()) > 0
    && (await input.first().isVisible().catch(() => false));
  if (!alreadyEditing) {
    const editBtn = page.getByRole('button', { name: `Edit ${fieldLabel}` });
    await expect(editBtn, `Edit-Button fuer "${fieldLabel}" nicht sichtbar`).toBeVisible({ timeout: 15000 });
    await editBtn.click();
    await page.waitForTimeout(800);
  }
  await expect(input, `Input "${fieldLabel}" nicht lokalisiert`).toHaveCount(1);
  await input.fill(value);
}

/* ------------------------------- Tests: AC1-AC4 ------------------------------ */

test.describe('SCRUM-561 Gutmachungs-Geste', () => {
  // Lazy Report-Grid + Inline-Flows brauchen mehr als 30 s (Haus 477/506/529)
  test.setTimeout(240000);
  // Virtualization-Trap (Haus 546): grosser Viewport, NICHT scrollen
  test.use({ viewport: { width: 1280, height: 2400 } });

  test('AC1: Geste-Record-Page zeigt Erfassungsfelder; Account-Related-List zeigt die Geste', async ({ page }) => {
    // Record-Page der Alpha-Geste: Erfassungsfelder aus der Metadaten-Labels
    await openRecordDetails(page, 'Goodwill_Geste__c', fx.alphaGeste);
    const snap = await snapshotUntil(page, /Geste-Typ/);
    for (const label of ['Geste-Typ', 'Wert (Euro)', 'Grund', 'Zusagedatum', 'Status', 'Kunde']) {
      expect(snap.includes(label),
        `AC1: Feld-Label "${label}" fehlt auf der Geste-Record-Page`).toBe(true);
    }
    // AC2 visible: Status-Wert 'Zugesagt' (50 EUR, keine Freigabe Pflicht)
    expect(snap.includes('Zugesagt'),
      'AC2 UI: Status "Zugesagt" fehlt auf der Alpha-Record-Page').toBe(true);
    // Fixture-Werte gerendert
    expect(snap.includes('E561 Kulanz Alpha'),
      'AC1 UI: Grund-Wert der Fixture fehlt auf der Record-Page').toBe(true);

    // AC1 Sichtbarkeit am Kunden: Related-List auf der Account-Seite.
    // Related Lists liegen im RELATED-Tab (Default beim Oeffnen), nicht in
    // Details. Die Layout-Related-List listet Geste_Typ/Wert/Status/Zusagedatum
    // (Account-Account Layout, SCRUM-561-Delta) — der Record-Name GG-xxxx ist
    // KEINE Spalte und wird deshalb nicht gerendert (gemessen per Screenshot
    // 24.12., Lauf 2). Assertion: Heading + Zeilenwerte der Fixture.
    await page.goto(`/lightning/r/Account/${fx.alphaAccount}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });
    await dismissGuidance(page);
    const accDeadline = Date.now() + 45000;
    let accSnap = '';
    for (;;) {
      accSnap = await page.ariaSnapshot();
      // Heading mit Zaehler (1) + Zeilenwerte: Gutschrift, 50 EUR (locale-
      // tolerant 50,00/50.00), Zugesagt
      if (accSnap.includes('Gutmachungs-Gesten') && /Gutmachungs-Gesten[^\n]*\(1\)/.test(accSnap)
          && accSnap.includes('Gutschrift') && /50[.,]00/.test(accSnap) && accSnap.includes('Zugesagt')) break;
      if (Date.now() > accDeadline) {
        throw new Error(`AC1 UI: Related-List zeigt die Fixture-Geste nicht (Heading: ${accSnap.includes('Gutmachungs-Gesten')}) nach 45s`);
      }
      await page.waitForTimeout(1500);
    }
    expect(accSnap, 'AC1 UI: Related-List-Heading mit Zaehler (1) fehlt').toMatch(/Gutmachungs-Gesten[^\n]*\(1\)/);
    expect(accSnap.includes('Gutschrift'), 'AC1 UI: Zeile fehlt (Geste-Typ Gutschrift)').toBe(true);
    expect(/50[.,]00/.test(accSnap), 'AC1 UI: Zeilenwert 50 EUR fehlt').toBe(true);
    expect(accSnap.includes('Zugesagt'), 'AC1 UI: Zeilenwert Status Zugesagt fehlt').toBe(true);
  });

  test('AC3/AC4: Status-Werte der Live-Trigger-Fixtures auf den Record-Pages', async ({ page }) => {
    // AC3: Beta 150 EUR -> 'Freigabe ausstehend'
    await openRecordDetails(page, 'Goodwill_Geste__c', fx.betaGeste);
    let snap = await snapshotUntil(page, /Freigabe ausstehend/);
    expect(snap.includes('E561 Servicekosten Beta'),
      'AC3 UI: Grund-Wert der Beta-Fixture fehlt').toBe(true);

    // AC4: Gamma Klein 30 EUR bei Summe 600 -> 'Freigabe ausstehend'
    await openRecordDetails(page, 'Goodwill_Geste__c', fx.gammaKlein);
    snap = await snapshotUntil(page, /Freigabe ausstehend/);
    expect(snap.includes('E561 Klein Gamma'),
      'AC4 UI: Grund-Wert der Gamma-Klein-Fixture fehlt').toBe(true);
  });

  test('AC5: Teamleiter lehnt ab — Ablehnungsgrund gespeichert und lesbar', async ({ page }) => {
    await openRecordDetails(page, 'Goodwill_Geste__c', fx.betaGeste);
    await snapshotUntil(page, /Freigabe ausstehend/);
    // Status -> Abgelehnt (devops-agent traegt Teamleiter-PS -> Guard laesst zu)
    await dismissGuidance(page); // Dialog kann spaet erscheinen (Haus 515)
    await page.getByRole('button', { name: 'Edit Status' }).click();
    await page.waitForTimeout(800);
    await pickPicklistOption(page, 'Status', 'Abgelehnt');
    // Ablehnungsgrundfill (Pflicht bei Abgelehnt, Guard a)
    await editTextField(page, 'Ablehnungsgrund', 'E561: Budget fuer dieses Quartal aufgebraucht');
    await saveEdit(page);

    // SOQL-Readback: Grund + Entscheidungs-Felder gesetzt
    const doc = shellJson(rawOut(`sf data query -q ${JSON.stringify(
      `SELECT Status__c, Ablehnungsgrund__c, Freigeber__c, Freigabedatum__c FROM Goodwill_Geste__c WHERE Id = '${fx.betaGeste}'`
    )} --target-org ${ORG} --json`));
    const rec = doc.result?.records?.[0];
    expect(rec, 'AC5: Beta-Geste nach Ablehnung nicht gelesen').toBeTruthy();
    expect(rec.Status__c, 'AC5: Status muss Abgelehnt sein').toBe('Abgelehnt');
    expect(rec.Ablehnungsgrund__c, 'AC5: Ablehnungsgrund muss gespeichert sein')
      .toBe('E561: Budget fuer dieses Quartal aufgebraucht');
    expect(rec.Freigeber__c, 'AC5: Freigeber muss gesetzt sein (wer hat entschieden)').toBeTruthy();
    expect(rec.Freigabedatum__c, 'AC5: Freigabedatum muss gesetzt sein').toBeTruthy();

    // UI: Grund fuer den Antragsteller lesbar (Record-Page neu geoeffnet)
    await openRecordDetails(page, 'Goodwill_Geste__c', fx.betaGeste);
    const snap = await snapshotUntil(page, /Budget fuer dieses Quartal/);
    expect(snap.includes('Abgelehnt'),
      'AC5 UI: Status "Abgelehnt" fehlt nach Reload').toBe(true);
  });

  test('AC6: Erledigt-Markierung setzt das Erledigungsdatum', async ({ page }) => {
    await openRecordDetails(page, 'Goodwill_Geste__c', fx.alphaGeste);
    await snapshotUntil(page, /Zugesagt/);
    // Status Zugesagt -> Erledigt (Owner oder Teamleiter; Alpha ist Zugesagt)
    await dismissGuidance(page); // Dialog kann spaet erscheinen (Haus 515)
    await page.getByRole('button', { name: 'Edit Status' }).click();
    await page.waitForTimeout(800);
    await pickPicklistOption(page, 'Status', 'Erledigt');
    await saveEdit(page);

    // SOQL-Readback: Erledigungsdatum = heute
    const doc = shellJson(rawOut(`sf data query -q ${JSON.stringify(
      `SELECT Status__c, Erledigungsdatum__c FROM Goodwill_Geste__c WHERE Id = '${fx.alphaGeste}'`
    )} --target-org ${ORG} --json`));
    const rec = doc.result?.records?.[0];
    expect(rec.Status__c, 'AC6: Status muss Erledigt sein').toBe('Erledigt');
    expect(rec.Erledigungsdatum__c, 'AC6: Erledigungsdatum muss gesetzt sein (Trigger-Write)').toBeTruthy();
    const heute = new Date().toISOString().slice(0, 10);
    expect(String(rec.Erledigungsdatum__c).slice(0, 10),
      'AC6: Erledigungsdatum muss heute sein').toBe(heute);

    // UI: Erledigungsdatum auf der Record-Page sichtbar. Datums-Render folgt
    // der BROWSER-Locale (Haus 555/558: en-US -> M/D/YYYY, Org-Locale de ->
    // DD.MM.YYYY) — heute in BEIDEN Formaten pruefen.
    await openRecordDetails(page, 'Goodwill_Geste__c', fx.alphaGeste);
    const snap = await snapshotUntil(page, /Erledigungsdatum/);
    expect(snap.includes('Erledigt'), 'AC6 UI: Status "Erledigt" fehlt nach Reload').toBe(true);
    const now = new Date();
    const de = `${String(now.getDate()).padStart(2, '0')}.${String(now.getMonth() + 1).padStart(2, '0')}.${now.getFullYear()}`;
    const us = `${now.getMonth() + 1}/${now.getDate()}/${now.getFullYear()}`;
    expect(snap.includes(de) || snap.includes(us),
      `AC6 UI: Erledigungsdatum (${de} / ${us}) fehlt auf der Record-Page`).toBe(true);
  });

  test('AC7: ListView SCRUM561_Ueberfaellig zeigt die ueberfaellige Geste + Reminder-FeedItem', async ({ page }) => {
    // Teil 1: ListView rendert die Delta-Geste (Haus-Memory: ListViews rendern
    // NUR unter /lightning/o/<Obj>/list?filterName=<Name>, grid-Rollen).
    await page.goto('/lightning/o/Goodwill_Geste__c/list?filterName=SCRUM561_Ueberfaellig',
      { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });
    const grid = page.getByRole('grid').first();
    await grid.waitFor({ state: 'visible', timeout: 30000 });
    const snap = await snapshotUntil(page, new RegExp(fx.deltaName.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')), 30000);
    expect(snap.includes('Ueberfaellige Gesten'),
      'AC7 UI: ListView-Label fehlt').toBe(true);

    // Teil 2: Reminder-Batch live ausfuehren (simuliert den 05:00-Lauf) und
    // FeedItem an den Owner pruefen. Batch ist async — pollen statt annehmen.
    rawOut(`sf apex run --file ${BATCH_FILE} --target-org ${ORG}`);
    const q = `SELECT Id, Body FROM FeedItem WHERE ParentId = '${fx.owner}' AND CreatedDate = TODAY`;
    let feedFound = false;
    const deadline = Date.now() + 240000; // Memory: async >= 4 min budget
    while (Date.now() < deadline) {
      const doc = shellJson(rawOut(`sf data query -q ${JSON.stringify(q)} --target-org ${ORG} --json`));
      const feeds = doc.result?.records ?? [];
      feedFound = feeds.some((f: any) => typeof f.Body === 'string'
        && f.Body.includes('UEBERFAELLIGE GUTMACHUNGS-GESTE')
        && f.Body.includes(fx.deltaName));
      if (feedFound) break;
      await page.waitForTimeout(10000);
    }
    expect(feedFound,
      'AC7: Reminder-Batch hat kein FeedItem mit ueberfaelliger Geste an den Owner erzeugt (240 s)').toBe(true);
  });

  test('AC8: Monatsuebersicht-Report zeigt Anzahl, Gruende und Summe', async ({ page }) => {
    await page.goto(`/lightning/r/${REPORT_ID}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });

    // lightningReportApp-Frame finden (Haus 477: frames enumerieren)
    let frame = null as any;
    const fDeadline = Date.now() + 60000;
    while (Date.now() < fDeadline) {
      frame = page.frames().find(f => f.url().includes('lightningReportApp'));
      if (frame) break;
      await page.waitForTimeout(2000);
    }
    expect(frame, 'AC8: lightningReportApp-Frame nicht gefunden').toBeTruthy();

    // Total Records stabil lesen (zwei Lesen 4 s auseinander, Haus 529)
    async function totalRecords(): Promise<number> {
      const body = await frame!.locator('body').ariaSnapshot();
      const m = body.match(/Total Records[:\s]*(\d+)/i) ?? body.match(/(\d+)\s+Records/i);
      return m ? Number(m[1]) : -1;
    }
    let t1 = -1, t2 = -1;
    const gDeadline = Date.now() + 120000;
    while (Date.now() < gDeadline) {
      t1 = await totalRecords();
      if (t1 > 0) { await page.waitForTimeout(4000); t2 = await totalRecords(); if (t2 === t1) break; }
      await page.waitForTimeout(2000);
    }
    expect(t1, 'AC8: Report-Total bleibt ausbleibend/instabil').toBeGreaterThan(0);
    expect(t2, 'AC8: Report-Total instabil (zwei Lesen 4 s auseinander)').toBe(t1);

    // Ground-Truth: SOQL-Zaehler laufender Monat (Reportfilter CreatedDate
    // INTERVAL_THISMONTH) — Haus 529: Report muss den SOQL-Zaehler treffen.
    const soql = soqlCount(`SELECT COUNT() FROM Goodwill_Geste__c WHERE CreatedDate = THIS_MONTH`);
    expect(t1, `AC8: Report-Total (${t1}) weicht vom SOQL-Zaehler (${soql}) ab`).toBe(soql);

    // Gruppierung nach Grund: Fixture-Gruppen im Frame-Snapshot
    const bodySnap = await frame!.locator('body').ariaSnapshot();
    expect(bodySnap.includes('E561 Kulanz Alpha'),
      'AC8: Grund-Gruppe "E561 Kulanz Alpha" fehlt im Report').toBe(true);
    expect(bodySnap.includes('E561 Klein Gamma'),
      'AC8: Grund-Gruppe "E561 Klein Gamma" fehlt im Report').toBe(true);
    // Summen-Spalte vorhanden (Grand Total gerendert)
    expect(bodySnap, 'AC8: Grand Total fehlt im Report').toMatch(/Grand Total|Gesamt/i);
  });
});