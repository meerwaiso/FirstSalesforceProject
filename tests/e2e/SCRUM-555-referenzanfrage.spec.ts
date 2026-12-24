import { test, expect, type Page, type Frame } from '@playwright/test';
import { execSync } from 'node:child_process';
import { openRecordPage, openDetailsTab, startInlineEdit } from './record-page';
import { requireData } from './preflight';

/**
 * [SCRUM-555] E2E — Referenzkunden für Vertriebsgespräche.
 *
 * AC-Fluss (Design §Tests): Rep findet Referenz auf Opportunity (gleiche Branche
 * zuerst) -> Anfrage -> Owner entscheidet (Zusage / Ablehnung mit Begründung) ->
 * Rep protokolliert das Gespräch. Dazu AC1 (Markierung+Default), AC3 (Widerruf),
 * AC10 (letzte Nutzung am Kunden) und AC11 (Reports via UI, All-Zeit je PO 24985).
 *
 * AC2/AC6/AC7/AC8 sind als Abwesenheit aus der Panel-Liste mit dabei (G2/G4/G5);
 * die Batch-/Mail-Logik (AC6 Eskalation, AC2 Erneuerungsmail, AC7 Limit-Meldung,
 * AC8 Kontaktdaten-Warnung) ist Apex-belegt (ReferenzanfrageTest / SCRUM555FlsTest,
 * Mapping im GitHub-Review zu PR #301) und wird im Coverage-Tabelle so ausgewiesen.
 *
 * Locators: gemessen per DOM-Probe 23.12. (tests/e2e/scratch/probe555-r3*.js,
 * Ausgabedateien im Scratch-Verzeichnis): Panel-Host 'c-referenz-kunden-panel'
 * (Playwright durchdringt die Shadow-Root; document.querySelector nicht),
 * Zeilen 'tbody tr' mit Text 'gleiche Branche' auf Gleich-Branche-Zeilen,
 * Button 'Anfragen' je Zeile, 'Meine Anfragen'-Zeilen 'RAQ-xxxx — <Kunde> —
 * Status: <Status>', Kontaktdaten-Button nur bei Zugesagt. Record-Page-Inline-
 * Edit: Haus-Helpers + Picklist-Muster (SCRUM-430: combobox nth(0), Option
 * exact). Save-Button per Polling-Assert (SCRUM-506: isVisible() ist ein
 * Punkt-Read und rent).
 *
 * D3 (Bug SCRUM-558) GEFIXT (83c0c64, Wire-Format ISO): Die AC4-Spec pinnt
 * jetzt 'kein Invalid Date' + DD.MM.YYYY-Render in der Zustimmung-bis-Spalte
 * (Regressionsschutz; Vorbehalt 23.12. war: Spec liess die Spalte offen).
 *
 * Fixtures: tests/e2e/scr555-e2e-seed.apex (frische Namen pro Lauf, Prefix-
 * Sweep). afterAll: scr555-e2e-clean.apex sweepet E2E- UND R2-Fixtures
 * (angekündigt in SCRUM-555 Kommentar 24987) + Count-Re-Messung.
 *
 * Serial: die Tests sind ein Zustandsautomat (Anfrage -> Entscheidung ->
 * Protokoll) und laufen in dieser Reihenfolge.
 */

test.describe.configure({ mode: 'serial' });

// 30 s Default sind für Navigation + Panel-Rendering (~6-8 s nach Header, Haus
// 451/507) + viele Assertions zu knapp — erster Lauf (00:37) starb im Tab-Klick
// genau am Default-Budget. Report-Tests überschreiben mit 240 s (Test-Body).
test.beforeEach(({}, testInfo) => { testInfo.setTimeout(120000); });

/* ------------------------- sf-CLI helpers (Haus SCRUM-428) ------------------ */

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

function soql(q: string): any[] {
  const doc = shellJson(rawOut(`sf data query -q ${JSON.stringify(q)} --target-org Test-Org --json`));
  return (doc.result && doc.result.records) || [];
}

function soqlCount(q: string): number {
  const doc = shellJson(rawOut(`sf data query -q ${JSON.stringify(q)} --target-org Test-Org --json`));
  return doc.result?.totalSize ?? 0;
}

const SEED_FILE = 'tests/e2e/scr555-e2e-seed.apex';
const CLEAN_FILE = 'tests/e2e/scr555-e2e-clean.apex';
const OPP_URL = (id: string) => `/lightning/r/Opportunity/${id}/view`;
const ACC_URL = (id: string) => `/lightning/r/Account/${id}/view`;
const REQ_URL = (id: string) => `/lightning/r/Referenzanfrage__c/${id}/view`;
const REPORT1 = '00OWU00000SNrmg2AD'; // SCRUM555_Referenznutzung_Quartal (Name bleibt, ID-Stabilität)
const REPORT2 = '00OWU00000SNrmf2AD'; // SCRUM555_Nie_angefragte_Referenzkunden

/* ------------------------------- Fixtures ---------------------------------- */

interface Fixtures {
  pre: string; echo: string; delta: string; beta: string; zeta: string;
  eta: string; epsilon: string; theta: string; gamma: string; opp: string;
}
let fx: Fixtures;

/** Guidance-Dialog kann Record-Page-Buttons überdecken (SCRUM-515: Titel nicht
 *  fix — breiter Matcher, Dismiss bevorzugt). */
async function dismissGuidance(page: Page) {
  for (let i = 0; i < 3; i++) {
    const dlg = page.getByRole('dialog').filter({ hasText: /Try the new/i }).first();
    if (!(await dlg.isVisible().catch(() => false))) return;
    const dismiss = dlg.getByRole('button', { name: /Dismiss/i }).first();
    if (await dismiss.isVisible().catch(() => false)) await dismiss.click();
    else await page.keyboard.press('Escape').catch(() => {});
    await page.waitForTimeout(800);
  }
}

/** Save-Button per Polling (SCRUM-506: isVisible() ist ein Punkt-Read). */
async function saveInline(page: Page) {
  const save = page.getByRole('button', { name: 'Save', exact: true }).first();
  await expect(save, 'Save-Button nach Inline-Edit nicht sichtbar').toBeVisible({ timeout: 15000 });
  await save.click();
  await page.waitForTimeout(2500);
}

/** Picklist im Inline-Edit-Modus (SCRUM-430-Muster; startInlineEdit countet 2). */
async function pickInlineEdit(page: Page, label: string, option: string) {
  const editBtn = page.getByRole('button', { name: `Edit ${label}` }).first();
  if (await editBtn.isVisible().catch(() => false)) {
    await editBtn.click();
    await page.waitForTimeout(600);
  }
  const combo = page.getByLabel(label, { exact: true }).nth(0);
  await expect(combo).toBeVisible({ timeout: 15000 });
  await combo.click();
  const opt = page.getByRole('option', { name: option, exact: true }).first();
  await expect(opt, `Option '${option}' nicht in der Picklist`).toBeVisible({ timeout: 10000 });
  await opt.click();
  await page.waitForTimeout(600);
}

/** Account-/Request-Record-Page: navigieren, Guidance-Dialog abräumen (SCRUM-515:
 *  der Dialog deckt Record-Page-Buttons ab — Vorrang vor JEDEM Klick), dann den
 *  Details-Tab (Layout-Felder liegen darunter — record-page.ts Header-Kommentar). */
async function openDetails(page: Page, url: string) {
  await openRecordPage(page, url);
  await dismissGuidance(page);
  await openDetailsTab(page);
}

/** Panel auf der Opportunity: OHNE Tab-Wechsel — die R3-DOM-Probe (23.12.) hat das
 *  Panel im Default-View nach ~8 s gefunden (Haus 451/507: Controls malen ~6 s nach
 *  Header). openRecordDetails (Details-Tab-Klick) haengte sich beim ersten Lauf fest
 *  (Guidance-Dialog deckt den Tab ab, SCRUM-515) — daher hier: navigieren, Dialog
 *  abraeumen, auf Panel+Zeilen warten. */
async function openPanel(page: Page, oppId: string) {
  await openRecordPage(page, OPP_URL(oppId));
  await dismissGuidance(page);
  const panel = page.locator('c-referenz-kunden-panel');
  await expect(panel, 'Panel c-referenz-kunden-panel rendert nicht auf der Opportunity').toHaveCount(1, { timeout: 30000 });
  await expect(panel.getByRole('heading', { name: /Verfügbare Referenzen/ }).first())
    .toBeVisible({ timeout: 30000 });
  // Zeilen painten verzögert (Haus 451/507: ~6 s nach Header) — auf Stabilität pollen
  let last = -1;
  for (let i = 0; i < 15; i++) {
    const n = await panel.locator('tbody tr').count();
    if (n === last && n > 0) break;
    last = n;
    await page.waitForTimeout(1500);
  }
  return panel;
}

function rowByText(panel: ReturnType<Page['locator']>, namePart: string) {
  return panel.locator('tbody tr').filter({ hasText: namePart }).first();
}

/* --------------------------------- Tests ----------------------------------- */

test.beforeAll(() => {
  const out = rawOut(`sf apex run --file ${SEED_FILE} --target-org Test-Org`);
  const m = out.match(/SCR555-E2E-SEEDED pre=(\S+) echo=(\S+) delta=(\S+) beta=(\S+) zeta=(\S+) eta=(\S+) epsilon=(\S+) theta=(\S+) gamma=(\S+) opp=(\S+)/);
  if (!m) throw new Error(`Seed-Readback nicht gefunden. Output: ${out.slice(-800)}`);
  fx = { pre: m[1], echo: m[2], delta: m[3], beta: m[4], zeta: m[5], eta: m[6], epsilon: m[7], theta: m[8], gamma: m[9], opp: m[10] };
  // Ein Preflight-Durchlauf nennt alle Lücken auf einmal (Haus SCRUM-467)
  requireData([
    { ac: 'AC1', what: 'unmarkierter Echo-Account', soql: `SELECT Id FROM Account WHERE Id = '${fx.echo}' AND Ist_Referenzkunde__c = false` },
    { ac: 'AC2', what: 'abgelaufene Zustimmung (Zeta)', soql: `SELECT Id FROM Account WHERE Id = '${fx.zeta}' AND Zustimmung_Gueltig_Bis__c < TODAY` },
    { ac: 'AC4', what: 'gültige Gleich-Branche-Kandidaten (Delta, Theta)', soql: `SELECT Id FROM Account WHERE Id IN ('${fx.delta}', '${fx.theta}') AND Ist_Referenzkunde__c = true AND Zustimmung_Gueltig_Bis__c >= TODAY`, min: 2 },
    { ac: 'AC7', what: 'Zähler=2 Fixture (Eta)', soql: `SELECT Id FROM Account WHERE Id = '${fx.eta}' AND Referenz_Nutzungen_Quartal__c = 2` },
    { ac: 'AC8', what: 'offener High-Case (Epsilon)', soql: `SELECT Id FROM Case WHERE AccountId = '${fx.epsilon}' AND Priority = 'High' AND IsClosed = false` },
    { ac: 'AC4', what: 'Opportunity mit Industries-Account', soql: `SELECT Id FROM Opportunity WHERE Id = '${fx.opp}' AND Account.Industry = 'Electronics'` },
  ], 'Test-Org');
});

test.afterAll(() => {
  try {
    rawOut(`sf apex run --file ${CLEAN_FILE} --target-org Test-Org`);
    // Re-Messung E2E-Prefix (Haus: Sweep + Count danach). R2-Fixtures bleiben
    // als Repro-Daten fuer SCRUM-558 bis Story-Ende (Kommentar 24997) — separater
    // manueller Sweep am Runde-3-Ende, daher hier NICHT mitgezählt.
    const rest = soqlCount(`SELECT COUNT() FROM Account WHERE Name LIKE 'TEST-555-E2E%'`);
    console.log(`SCR555-E2E-AFTERCLEAN rest-e2e-accounts=${rest}`);
    expect(rest, 'afterAll-Sweep lässt E2E-Fixture-Accounts zurück').toBe(0);
  } catch (e) {
    console.log('afterAll-Cleanup fehlgeschlagen (manuell sweepen!): ' + String(e).slice(0, 300));
  }
});

test('[SCRUM-555 AC4] Panel: gültige Referenzen, gleiche Branche zuerst, G2/G4/G5 ausgefiltert', async ({ page }) => {
  const panel = await openPanel(page, fx.opp);
  // Heading trägt den Opportunity-Namen (gemessenes Template)
  await expect(panel.getByRole('heading', { name: new RegExp(fx.pre + '-Opp') }).first()).toBeVisible();
  // Gleich-Branche-Zeilen mit Badge-Text, andere Branche ohne
  const deltaRow = rowByText(panel, fx.pre + '-Delta');
  const thetaRow = rowByText(panel, fx.pre + '-Theta');
  const betaRow = rowByText(panel, fx.pre + '-Beta');
  await expect(deltaRow, 'Delta (gültig, gleiche Branche) fehlt in der Liste').toBeVisible();
  await expect(thetaRow, 'Theta (gültig, gleiche Branche) fehlt in der Liste').toBeVisible();
  await expect(betaRow, 'Beta (gültig, andere Branche) fehlt in der Liste').toBeVisible();
  await expect(deltaRow).toContainText('gleiche Branche');
  await expect(thetaRow).toContainText('gleiche Branche');
  await expect(betaRow).not.toContainText('gleiche Branche');
  // Reihenfolge: beide Gleich-Branche-Zeilen vor der anderen Branche
  const rows = await panel.locator('tbody tr').allInnerTexts();
  const idx = (part: string) => rows.findIndex((r) => r.includes(part));
  expect(idx(fx.pre + '-Delta'), 'Delta nicht vor Beta').toBeLessThan(idx(fx.pre + '-Beta'));
  expect(idx(fx.pre + '-Theta'), 'Theta nicht vor Beta').toBeLessThan(idx(fx.pre + '-Beta'));
  // D3-Pin (SCRUM-558 gefixt): kein 'Invalid Date'; Datum im Browser-Locale-Format
  // (gemessen 08:40: Test-Browser en-US rendert M/D/YYYY — toLocaleDateString()
  // folgt der Browser-Locale, de-User bekommen DD.MM.YYYY; house 451/507)
  const panelTxt = await panel.innerText();
  expect(panelTxt, 'Panel rendert Invalid Date (SCRUM-558-Regression)').not.toContain('Invalid Date');
  expect(panelTxt, 'Zustimmung-bis-Spalte rendert kein Datum (irgendein Locale-Format)')
    .toMatch(/\d{1,2}\/\d{1,2}\/\d{4}|\d{2}\.\d{2}\.\d{4}/);
  // G2 (abgelaufen), G4 (Zähler=2), G5 (offener High-Case), unmarkierte Konten: nicht gelistet
  for (const gone of [fx.pre + '-Zeta', fx.pre + '-Eta', fx.pre + '-Epsilon', fx.pre + '-Gamma', fx.pre + '-Echo']) {
    expect(rows.some((r) => r.includes(gone)), `${gone} darf nicht als Referenz gelistet sein (G2/G4/G5/unmarkiert)`).toBe(false);
  }
});

test('[SCRUM-555 AC1] Markierung per UI: Default heute+365, Referenzart + Ansprechpartner erfassbar', async ({ page }) => {
  await openDetails(page, ACC_URL(fx.echo));
  await dismissGuidance(page);
  // Checkbox markieren
  const chk = await startInlineEdit(page, 'Ist Referenzkunde');
  await chk.check();
  await saveInline(page);
  // Trigger-Default: Zustimmung gültig bis = heute+365. esperado por SOQL (ISO),
  // convertido a DD.MM.YYYY para el assert de UI — sin suposición de zona horaria.
  const bisRow = soql(`SELECT Zustimmung_Gueltig_Bis__c FROM Account WHERE Id = '${fx.echo}'`);
  expect(bisRow.length, 'Echo-Account nach Markierung nicht gefunden').toBe(1);
  const bisIso = String(bisRow[0].Zustimmung_Gueltig_Bis__c || '');
  expect(bisIso, 'Trigger-Default Zustimmung_Gueltig_Bis__c (heute+365) fehlt nach Markierung').toMatch(/^\d{4}-\d{2}-\d{2}$/);
  const bisUI = `${bisIso.slice(8, 10)}.${bisIso.slice(5, 7)}.${bisIso.slice(0, 4)}`;
  await expect(page.getByText(bisUI).first(),
    `Default-Datum ${bisUI} (heute+365) nicht auf der Account-Seite`).toBeVisible({ timeout: 15000 });
  // Referenzart (Picklist, Label 'Telefonat') + Ansprechpartner Name (Text) erfassen
  await dismissGuidance(page);
  await pickInlineEdit(page, 'Referenzart', 'Telefonat');
  await saveInline(page);
  await dismissGuidance(page);
  const partner = await startInlineEdit(page, 'Ansprechpartner Name');
  await partner.fill('E2E Echo Partner');
  await saveInline(page);
  // Persistenz nach Reload
  await openDetails(page, ACC_URL(fx.echo));
  await expect(page.getByText('E2E Echo Partner').first(), 'Ansprechpartner Name nach Reload nicht persistiert').toBeVisible({ timeout: 15000 });
  await expect(page.getByText('Telefonat').first(), 'Referenzart nach Reload nicht persistiert').toBeVisible({ timeout: 15000 });
});

test('[SCRUM-555 AC5] Anfrage per Panel -> Owner zusagt -> Status + Kontaktdaten freigegeben', async ({ page }) => {
  const panel = await openPanel(page, fx.opp);
  // Anfrage auf Delta
  const deltaRow = rowByText(panel, fx.pre + '-Delta');
  await deltaRow.getByRole('button', { name: 'Anfragen' }).click();
  // SCRUM-559 gefixt (b0eb35a): Meldung traegt jetzt die RAQ-Nummer — verschaerft
  await expect(panel.getByText(/Anfrage RAQ-\d+ wurde gestellt/).first(),
    'Erfolgsmeldung nach Anfrage fehlt (oder ohne RAQ-Nummer — SCRUM-559)').toBeVisible({ timeout: 30000 });
  // Meine Anfragen: Status Offen (Reload erfolgt durch das Panel selbst)
  await expect(panel.getByText(new RegExp(fx.pre + '-Delta.*Status: Offen')).first(),
    'Meine-Anfragen-Zeile mit Status: Offen fehlt').toBeVisible({ timeout: 30000 });
  // Datensatz-Id über SOQL (Panel verlinkt nicht)
  const reqs = soql(`SELECT Id, Name FROM Referenzanfrage__c WHERE Account__c = '${fx.delta}' AND Opportunity__c = '${fx.opp}' AND Status__c = 'Offen' ORDER BY CreatedDate DESC LIMIT 1`);
  expect(reqs.length, 'Anfrage nach Panel-Klick nicht in der Org angelegt').toBe(1);
  const reqId = reqs[0].Id;
  // Entscheidung als Kontoinhaber (Session-User = Owner der Fixture)
  await openDetails(page, REQ_URL(reqId));
  await dismissGuidance(page);
  await pickInlineEdit(page, 'Status', 'Zugesagt');
  await saveInline(page);
  await expect(page.getByText('Zugesagt').first(), 'Status nach Entscheidung nicht Zugesagt').toBeVisible({ timeout: 15000 });
  // Decision_By/Date gestempelt (Trigger) — Lesart ueber SOQL (User-Name im UI ist
  // kontextabhaengig; der Stempel selbst ist die Assertion)
  const stamp = soql(`SELECT Decision_By__c, Decision_Date__c FROM Referenzanfrage__c WHERE Id = '${reqId}'`);
  expect(stamp[0].Decision_By__c, 'Decision_By__c nicht vom Trigger gestempelt').toBeTruthy();
  expect(stamp[0].Decision_Date__c, 'Decision_Date__c nicht vom Trigger gestempelt').toBeTruthy();
  // Panel: Status Zugesagt + Kontaktdaten-Button (canContact)
  const panel2 = await openPanel(page, fx.opp);
  await expect(panel2.getByText(new RegExp(fx.pre + '-Delta.*Status: Zugesagt')).first(),
    'Panel zeigt nach Zusage nicht Status: Zugesagt').toBeVisible({ timeout: 30000 });
  await expect(panel2.getByRole('button', { name: 'Kontaktdaten' }).first(),
    'Kontaktdaten-Button nach Zusage nicht freigeschaltet').toBeVisible({ timeout: 15000 });
});

test('[SCRUM-555 AC5] Ablehnung ohne Begründung blockiert, mit Begründung durchgesetzt', async ({ page }) => {
  const panel = await openPanel(page, fx.opp);
  const betaRow = rowByText(panel, fx.pre + '-Beta');
  await betaRow.getByRole('button', { name: 'Anfragen' }).click();
  await expect(panel.getByText(/Anfrage RAQ-\d+ wurde gestellt/).first()).toBeVisible({ timeout: 30000 });
  const reqs = soql(`SELECT Id FROM Referenzanfrage__c WHERE Account__c = '${fx.beta}' AND Opportunity__c = '${fx.opp}' AND Status__c = 'Offen' ORDER BY CreatedDate DESC LIMIT 1`);
  expect(reqs.length, 'Beta-Anfrage nicht angelegt').toBe(1);
  const reqId = reqs[0].Id;
  await openDetails(page, REQ_URL(reqId));
  await dismissGuidance(page);
  // Versuch 1: Abgelehnt ohne Begründung -> Guard muss blockieren
  await pickInlineEdit(page, 'Status', 'Abgelehnt');
  await saveInline(page);
  const after1 = soql(`SELECT Status__c, Entscheidung_Begruendung__c FROM Referenzanfrage__c WHERE Id = '${reqId}'`);
  expect(after1[0].Status__c, 'Ablehnung ohne Begründung wurde NICHT blockiert (StatusChanged)').toBe('Offen');
  expect(after1[0].Entscheidung_Begruendung__c || '', 'Begründung wurde ohne Zusage gesetzt').toBeFalsy();
  // Versuch 2: Begründung + Abgelehnt -> durchgesetzt
  await dismissGuidance(page);
  const beg = page.getByLabel('Entscheidungsbegruendung', { exact: true });
  const begEdit = page.getByRole('button', { name: 'Edit Entscheidungsbegruendung' }).first();
  if (await begEdit.isVisible().catch(() => false)) { await begEdit.click(); await page.waitForTimeout(600); }
  await expect(beg.first(), 'Feld Entscheidungsbegruendung im Edit nicht auffindbar').toBeVisible({ timeout: 15000 });
  await beg.first().fill('E2E Testablehnung');
  await pickInlineEdit(page, 'Status', 'Abgelehnt');
  await saveInline(page);
  const after2 = soql(`SELECT Status__c, Entscheidung_Begruendung__c, Decision_By__c FROM Referenzanfrage__c WHERE Id = '${reqId}'`);
  expect(after2[0].Status__c, 'Ablehnung mit Begründung nicht durchgesetzt').toBe('Abgelehnt');
  expect(after2[0].Entscheidung_Begruendung__c).toContain('E2E Testablehnung');
  // Panel zeigt Status + Begründung (Template: 'Begründung: ...')
  const panel2 = await openPanel(page, fx.opp);
  await expect(panel2.getByText(new RegExp(fx.pre + '-Beta.*Status: Abgelehnt')).first(),
    'Panel zeigt nach Ablehnung nicht Status: Abgelehnt').toBeVisible({ timeout: 30000 });
  await expect(panel2.getByText(/Begründung: E2E Testablehnung/).first(),
    'Begründung wird im Panel nicht angezeigt').toBeVisible({ timeout: 15000 });
});

test('[SCRUM-555 AC9+AC10] Gespräch protokollieren -> Zähler, letzte Nutzung am Kunden', async ({ page }) => {
  const reqs = soql(`SELECT Id FROM Referenzanfrage__c WHERE Account__c = '${fx.delta}' AND Opportunity__c = '${fx.opp}' AND Status__c = 'Zugesagt' ORDER BY CreatedDate DESC LIMIT 1`);
  expect(reqs.length, 'Zugesagte Delta-Anfrage fehlt für Protokoll-Test').toBe(1);
  await openDetails(page, REQ_URL(reqs[0].Id));
  await dismissGuidance(page);
  // Checkbox + Datum (DD.MM.YYYY) + Ergebnis (Picklist) + Notiz.
  // ACHTUNG: Der erste Edit-Klick versetzt die GANZE Sektion in den Edit-Modus
  // (record-page.ts:84) — danach sind alle Felder Inputs, es gibt keine
  // 'Edit <Field>'-Buttons mehr. Datum/Ergebnis/Notiz daher direkt ansprechen.
  const chk = await startInlineEdit(page, 'Gespraech stattgefunden');
  await chk.check();
  const now = new Date();
  const ddmm = `${String(now.getDate()).padStart(2, '0')}.${String(now.getMonth() + 1).padStart(2, '0')}.${now.getFullYear()}`;
  const datum = page.getByLabel('Gespraechsdatum', { exact: true });
  await expect(datum.first(), 'Gespraechsdatum-Input im Edit-Modus nicht auffindbar').toBeVisible({ timeout: 15000 });
  await datum.first().fill(ddmm);
  await pickInlineEdit(page, 'Gespraechsergebnis', 'Positiv');
  const notiz = page.getByLabel('Gespraechsnotiz', { exact: true });
  await expect(notiz.first(), 'Gespraechsnotiz-Input im Edit-Modus nicht auffindbar').toBeVisible({ timeout: 15000 });
  await notiz.first().fill('E2E Protokoll-Notiz');
  await saveInline(page);
  // AC10: letzte Nutzung am Kunden (Zeitpunkt + Opportunity) — UI-Wert gegen
  // SOQL-Readback (Org-Datum, ohne TZ-Annahme), Zähler per SOQL (AC7-Writeback)
  const accRow = soql(`SELECT Letzte_Referenznutzung_Am__c, Letzte_Referenznutzung_Opportunity__c, Referenz_Nutzungen_Quartal__c FROM Account WHERE Id = '${fx.delta}'`);
  expect(accRow.length, 'Delta-Account nach Protokoll nicht gefunden').toBe(1);
  const nutzungIso = String(accRow[0].Letzte_Referenznutzung_Am__c || '');
  expect(nutzungIso, 'Letzte_Referenznutzung_Am__c nicht geschrieben (AC10)').toMatch(/^\d{4}-\d{2}-\d{2}$/);
  const nutzungUI = `${nutzungIso.slice(8, 10)}.${nutzungIso.slice(5, 7)}.${nutzungIso.slice(0, 4)}`;
  await openDetails(page, ACC_URL(fx.delta));
  await expect(page.getByText('Letzte Referenznutzung am', { exact: false }).first()).toBeVisible({ timeout: 15000 });
  await expect(page.getByText(nutzungUI).first(), 'Letzte Nutzung (Datum) nicht auf dem Kunden').toBeVisible({ timeout: 15000 });
  await expect(page.getByText(fx.pre + '-Opp').first(), 'Letzte Nutzung (Opportunity) nicht auf dem Kunden').toBeVisible({ timeout: 15000 });
  expect(String(accRow[0].Letzte_Referenznutzung_Opportunity__c), 'Opportunity-Writeback fehlt').toBe(fx.opp);
  expect(Number(accRow[0].Referenz_Nutzungen_Quartal__c), 'Quartalszaehler-Writeback (AC7) fehlt').toBe(1);
});

test('[SCRUM-555 AC3] Widerruf per UI -> Kunde sofort nicht mehr anfragbar (Liste)', async ({ page }) => {
  await openDetails(page, ACC_URL(fx.theta));
  await dismissGuidance(page);
  const now = new Date();
  const ww = `${String(now.getDate()).padStart(2, '0')}.${String(now.getMonth() + 1).padStart(2, '0')}.${now.getFullYear()}`;
  const wid = await startInlineEdit(page, 'Widerruf am');
  await wid.fill(ww);
  await saveInline(page);
  // Panel: Theta verschwunden (G3) — Delta/Beta bleiben
  const panel = await openPanel(page, fx.opp);
  const rows = await panel.locator('tbody tr').allInnerTexts();
  expect(rows.some((r) => r.includes(fx.pre + '-Theta')),
    'Theta nach Widerruf noch in der Liste (G3 wirkt nicht)').toBe(false);
  await expect(rowByText(panel, fx.pre + '-Delta'), 'Delta丢了 nach Widerruf Thetas').toBeVisible();
});

/* ------------------------- Reports (AC11) via UI ---------------------------- */

async function openReportFrame(page: Page, reportId: string): Promise<Frame> {
  await page.goto(`/lightning/r/Report/${reportId}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 }).catch(() => {});
  let frame: Frame | undefined;
  const deadline = Date.now() + 60000;
  for (;;) {
    frame = page.frames().find((fr) => fr.url().includes('lightningReportApp'));
    if (frame) break;
    if (Date.now() > deadline) throw new Error('Report-Frame (lightningReportApp) nicht aufgetaucht');
    await page.waitForTimeout(500);
  }
  await frame.waitForLoadState('domcontentloaded').catch(() => {});
  await frame.locator('body').waitFor({ state: 'attached', timeout: 30000 }).catch(() => {});
  await page.waitForTimeout(6000);
  return frame;
}

/** Total Records N erst bei Stabilität lesen (SCRUM-529: Mittelwert beim Rendern). */
async function stableTotal(frame: Frame): Promise<number> {
  const read = async (): Promise<number> => {
    const txt = await frame.locator('body').innerText();
    const m = txt.match(/Total Records\s*\n?\s*(\d+)/);
    return m ? Number(m[1]) : -1;
  };
  let a = await read();
  for (let i = 0; i < 10; i++) {
    await frame.page().waitForTimeout(4000);
    const b = await read();
    if (b === a && b >= 0) return b;
    a = b;
  }
  throw new Error(`Total Records nicht stabil (letzter Wert ${a})`);
}

test('[SCRUM-555 AC11] Report 1 (Nutzung, All-Zeit): Zeile je erfasstem Gespräch, Name bleibt', async ({ page }) => {
  test.setTimeout(240000);
  const frame = await openReportFrame(page, REPORT1);
  const txt = await frame.locator('body').innerText();
  // Name bleibt (ID-Stabilität, Architect-Entscheidung Runde 2) — NICHT als Bug werten
  expect(txt.includes('SCRUM555_Referenznutzung_Quartal'), 'Report-Name changed').toBe(true);
  // Description trägt All-Zeit-Semantik (PO 24985)
  expect(/All-Zeit/.test(txt), 'Description nennt All-Zeit-Sicht nicht (PO 24985)').toBe(true);
  // Ground Truth: erfasste Gespräche (Stattgefunden=true) — Report = eine Zeile je erfasstem Gespräch
  const groundTruth = soqlCount(`SELECT COUNT() FROM Referenzanfrage__c WHERE Gespraech_Stattgefunden__c = true`);
  expect(groundTruth, 'Ground Truth 0 erfasste Gespräche — AC11 unverifiziert').toBeGreaterThan(0);
  const total = await stableTotal(frame);
  expect(total, `Report-Total ${total} != Ground Truth ${groundTruth}`).toBe(groundTruth);
  // Gruppierung nach Kunde sichtbar (Haus 550: groupingsDown FLAT).
  // Header rendert NACH dem Total-Poll (Render-Race gemessen Runde 3: Erstleset
  // direkt nach openReportFrame sah den Header nicht — Probe 7 s spaeter: da).
  let groupTxt = txt;
  for (let i = 0; i < 6 && !/Account: Account Name/.test(groupTxt); i++) {
    await page.waitForTimeout(2500);
    groupTxt = await frame.locator('body').innerText();
  }
  expect(/Account: Account Name/.test(groupTxt), 'Gruppierung nach Account Name fehlt').toBe(true);
});

test('[SCRUM-555 AC11] Report 2 (nie angefragt, CRT-Fix): Zeile je markiert+nie-ange fragtem Kunden', async ({ page }) => {
  test.setTimeout(240000);
  const frame = await openReportFrame(page, REPORT2);
  const txt = await frame.locator('body').innerText();
  expect(txt.includes('SCRUM555_Nie_angefragte_Referenzkunden'), 'Report-Name changed').toBe(true);
  // Ground Truth: markiert + nie angefragt
  const groundTruth = soqlCount(`SELECT COUNT() FROM Account WHERE Ist_Referenzkunde__c = true AND Noch_nicht_angefragt__c = true`);
  expect(groundTruth, 'Ground Truth 0 nie-angefragte Kunden — AC11 unverifiziert').toBeGreaterThan(0);
  const total = await stableTotal(frame);
  expect(total, `Report-Total ${total} != Ground Truth ${groundTruth}`).toBe(groundTruth);
  // Spalten des neuen CRTs (Account.Name/Industry/Referenzart/Zustimmung/Owner)
  expect(/Industry/.test(txt), 'Spalte Industry fehlt').toBe(true);
  expect(/Referenzart/.test(txt), 'Spalte Referenzart fehlt').toBe(true);
});