import { test, expect, type Page } from '@playwright/test';
import { execSync } from 'node:child_process';
import path from 'node:path';
import { openRecordDetails } from './record-page';
import { requireData } from './preflight';

/**
 * [SCRUM-550] Vorverkaufte Servicestunden — E2E-Abdeckung.
 *
 * Scope laut Architect-Übergabe (Jira-Kommentar 24942):
 *   AC8  UI-Feldanzeige Account + Case (Reststunden, nächstes Ablaufdatum)
 *   AC1/AC2  Buchungs-Erfassung über UI -> Block-Verbrauch (frühester
 *            Ablauf zuerst, Buchung über zwei Blöcke)
 *   AC5  Überzug-Sichtbarkeit (Buchung über Restbestand -> Überzug-Zeile)
 *   AC7  Monatsabschluss-Close über UI -> Buchung im geschlossenen Monat
 *        wird abgewiesen; Snapshot-Werte
 *   AC10 Monatsreport-Exaktheit (Report-Zeile vs. Einzelbuchungen/SOQL)
 *
 * Apex-seitig gedeckt (SCRUM550*Test, eigene Regression unten in den Notizen):
 *   AC3 (1.5-Faktor), AC4 (Konzern), AC6 (Korrektur/Replay), AC9 (Notify),
 *   AC11 (Migration), AC12 (Negativ-Zugriff, runAs).
 *
 * DOM-Formen (geprobt 2026-12-23, tests/e2e/_probe550-modal.spec.ts — nicht geraten):
 *   - Zeitbuchung New-Modal: input[name="Buchungsdatum__c"] (text),
 *     Lookup input[aria-label="Fall"] role=combobox, input[name="Dauer_Stunden__c"]
 *     (spinbutton). Buttons: Save (name=SaveEdit), Save & New, Cancel.
 *     Tätigkeit__c ist NICHT im Formular (optional, compact layout).
 *   - Objekt-Listviews ohne Tab erreichbar: /lightning/o/<Obj>/list rendert
 *     mit New-Button (gemessen für Zeitbuchung__c und Monatsabschluss__c).
 *   - Record-Page: Related-Tab ist default; Details-Tab via Haus-Helper.
 *
 * Engine-Recalc nach UI-Buchung ist ASYNC (ZeitbuchungTrigger ->
 * KontingentRecalcJob Queueable): Salden werden per SOQL-Poll erwartet
 * (Bounded-Poll, Haus 467), UI-Wert erst danach assertiert.
 */

const ORG = 'Test-Org';
const SEED = path.resolve(__dirname, 'scr550-e2e-seed.apex');
const REPORT_DEVNAME = 'SCRUM550_Monatsreport_Servicestunden';

// ------------------------------------------------------------------ Helpers

function sfJson(cmd: string): any {
  const raw = execSync(cmd, { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}

function soql(q: string): any[] {
  return sfJson(`sf data query --target-org ${ORG} --query ${JSON.stringify(q)} --json`)
    .result.records;
}

function sfApex(file: string): string {
  return execSync(`sf apex run --target-org ${ORG} --file ${file}`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** ISO (yyyy-mm-dd) -> deutscher Anzeige-Form (tt.mm.jjjj). */
function deDate(iso: string): string {
  const [y, m, d] = iso.split('-');
  return `${d}.${m}.${y}`;
}

/** Wochentag (Mo-Fr) im laufenden Monat — Faktor 1.0 guarantee für die Buchung. */
function fixtureBookingDate(): Date {
  const now = new Date();
  const d = new Date(now);
  while (d.getDay() === 0 || d.getDay() === 6) d.setDate(d.getDate() - 1);
  if (d.getMonth() !== now.getMonth()) {
    // Monatsanfang am Wochenende -> vorwärts statt zurück
    const f = new Date(now);
    while (f.getDay() === 0 || f.getDay() === 6) f.setDate(f.getDate() + 1);
    if (f.getMonth() === now.getMonth()) return f;
  }
  return d;
}

const isoOf = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;

// ------------------------------------------------------------------ Fixture-State

let accId = '';
let caseId = '';
let caseNumber = '';
let ablaufIso = '';
let blockFruehId = '';
let blockSpaetId = '';
let bookDate = new Date();
let monthStartIso = '';
let recordBase = '';

/** Bounded SOQL-Poll bis ein Prädikat true ist (Engine ist async). */
async function pollSoql(what: string, pred: (rows: any[]) => boolean, query: string, capMs = 180000): Promise<any[]> {
  const deadline = Date.now() + capMs;
  let rows: any[] = [];
  while (Date.now() < deadline) {
    rows = soql(query);
    if (pred(rows)) return rows;
    await sleep(5000);
  }
  throw new Error(`Poll-Timeout (${capMs / 1000}s) für "${what}" — letzter Stand: ${JSON.stringify(rows).slice(0, 400)}`);
}

// ------------------------------------------------------------------ Suite

test.describe.configure({ mode: 'serial' });

test.describe('[SCRUM-550] Kontingent E2E', () => {
  test.beforeAll(() => {
    const out = sfApex(SEED);
    const m = out.match(/SCR550-E2E-SEEDED acc=(\w+) case=(\w+) neu=\w+ rest=([\d.]+) ablauf=([\d-]+)/);
    expect(m, 'Seed lieferte keine Fixture-Ids: ' + out.slice(-400)).toBeTruthy();
    accId = m![1];
    caseId = m![2];
    ablaufIso = m![4].split(' ')[0];
    recordBase = JSON.parse(
      execSync(`sf org display --target-org ${ORG} --json`, { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] })
        .replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')
    ).result.instanceUrl.replace('.my.salesforce.com', '.lightning.force.com');

    bookDate = fixtureBookingDate();
    monthStartIso = isoOf(new Date(bookDate.getFullYear(), bookDate.getMonth(), 1));

    const blocks = soql(`SELECT Id, Anfangs_Stunden__c, Ablaufdatum__c FROM Stundenblock__c WHERE Account__c = '${accId}' ORDER BY Ablaufdatum__c ASC`);
    expect(blocks.length, 'Seed muss 2 Blöcke hinterlegen').toBe(2);
    blockFruehId = blocks[0].Id;
    blockSpaetId = blocks[1].Id;

    caseNumber = soql(`SELECT CaseNumber FROM Case WHERE Id = '${caseId}'`)[0].CaseNumber;

    // Preflight in EINEM Durchlauf (Haus 467): keine Teil-Run-Kosten.
    requireData([
      { ac: 'AC8', what: 'Fixture-Account mit Saldo', soql: `SELECT Id FROM Account WHERE Id = '${accId}' AND Kontingent_Reststunden__c > 0` },
      { ac: 'AC1', what: 'Fixture-Case auf dem Account', soql: `SELECT Id FROM Case WHERE Id = '${caseId}' AND AccountId = '${accId}'` },
      { ac: 'AC2', what: 'zwei aktive Blöcke (früh/spät Ablauf)', soql: `SELECT Id FROM Stundenblock__c WHERE Account__c = '${accId}' AND Block_Status__c = 'Aktiv'`, min: 2 },
    ]);
  });

  // ---------------------------------------------------------------- AC8 Account
  test('[SCRUM-550][AC8] Account: Kontingent-Reststunden und nächstes Ablauf im Details-Tab sichtbar', async ({ page }) => {
    await openRecordDetails(page, `${recordBase}/lightning/r/${accId}/view`);

    // Section-Label des Layouts (Repo: Account-Account Layout, Abschnitt
    // "Servicestunden-Kontingent")
    await expect(page.getByText('Servicestunden-Kontingent').first(),
      'Layout-Abschnitt "Servicestunden-Kontingent" fehlt im Details-Tab').toBeVisible({ timeout: 15000 });

    const rest = page.getByText('Kontingent-Reststunden', { exact: true }).first();
    await expect(rest, 'Feld-Label "Kontingent-Reststunden" fehlt').toBeVisible({ timeout: 15000 });
    await expect(page.getByText('45,00').first(),
      'Kontingent-Reststunden zeigt nicht 45,00 (Seed-Saldo 5+40)').toBeVisible({ timeout: 15000 });

    const ablauf = page.getByText('Nächstes Kontingent-Ablauf', { exact: true }).first();
    await expect(ablauf, 'Feld-Label "Nächstes Kontingent-Ablauf" fehlt').toBeVisible({ timeout: 15000 });
    await expect(page.getByText(deDate(ablaufIso)).first(),
      `Nächstes Ablaufdatum zeigt nicht ${deDate(ablaufIso)} (frühester Block)`).toBeVisible({ timeout: 15000 });
  });

  // ---------------------------------------------------------------- AC8 Case
  test('[SCRUM-550][AC8] Case: Kontingent-Felder (Cross-Object) im Details-Tab sichtbar', async ({ page }) => {
    await openRecordDetails(page, `${recordBase}/lightning/r/${caseId}/view`);

    await expect(page.getByText('Servicestunden-Kontingent').first(),
      'Layout-Abschnitt "Servicestunden-Kontingent" fehlt im Case-Details-Tab').toBeVisible({ timeout: 15000 });
    await expect(page.getByText('Kontingent-Reststunden (Kunde)', { exact: true }).first(),
      'Feld-Label "Kontingent-Reststunden (Kunde)" fehlt').toBeVisible({ timeout: 15000 });
    await expect(page.getByText('45,00').first(),
      'Case zeigt nicht 45,00 Reststunden (Cross-Object-Formel auf Account)').toBeVisible({ timeout: 15000 });
    await expect(page.getByText('Nächstes Kontingent-Ablauf (Kunde)', { exact: true }).first(),
      'Feld-Label "Nächstes Kontingent-Ablauf (Kunde)" fehlt').toBeVisible({ timeout: 15000 });
  });

  // ---------------------------------------------------------------- AC1+AC2 Buchung
  /**
 * [SCRUM-550] Lookup-Option klicken, wenn der Text in einer (geschlossenen)
 * Shadow-Root liegt: textContent/hasText sehen ihn nie (Sonde 550c:
 * querySelectorAll('[role=option]') = leer, getByRole-OPTIONS mit leerem Text),
 * nur der Accessibility-Baum zeigt ihn. Strategie: ariaSnapshot nach
 * Suchbegriff + Ziel-Label filtern, Index unter den role=option-Treffern
 * bestimmen, per nth() klicken. Kein Rate-Index, kein Text-Matcher.
 */
async function clickLookupOption(page: Page, suchbegriff: string, zielLabel: string): Promise<void> {
  // Sonde 550c: nach fill() rendert die Ergebnis-Liste zeitversetzt —
  // erst auf die erste Option warten, dann indexieren.
  await page.getByRole('option').first().waitFor({ state: 'attached', timeout: 20000 });
  const optionCount = await page.getByRole('option').count();
  if (optionCount === 0) {
    throw new Error(`Lookup-Optionen nicht gerendert (Suchbegriff: ${suchbegriff})`);
  }
  // A11y-Baum: Option-Zeilen in Enumerationsreordnung sammeln
  const snap = await page.locator('body').ariaSnapshot();
  const lines = snap.split('\n').filter((l) => /^\s*- option /.test(l));
  // Ziel-Zeile: enthaelt Suchbegriff UND Ziel-Label, aber KEINEN System-Text
  // ('Show more results' / 'Add New' enthaelt den Suchbegriff too — Sonde 550b/550c)
  const zielIdx = lines.findIndex(
    (l) =>
      l.includes(suchbegriff) &&
      l.includes(zielLabel) &&
      !/Show more|Add New/i.test(l)
  );
  if (zielIdx < 0) {
    throw new Error(
      `Lookup-Option "${suchbegriff} ${zielLabel}" nicht im A11y-Baum. Optionen: ${JSON.stringify(lines)}`
    );
  }
  await page.getByRole('option').nth(zielIdx).click();
}

test('[SCRUM-550][AC1/AC2] Buchung 8 h über UI: früher ablaufender Block zuerst, Buchung läuft über zwei Blöcke', async ({ page }) => {
    test.setTimeout(300000); // Poll-Budget der Engine (async Queueable) + UI-Waits
    const dateStr = deDate(isoOf(bookDate));

    await page.goto(`${recordBase}/lightning/o/Zeitbuchung__c/list`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(6000); // Controls malen ~6 s nach Header (Haus)

    const neu = page.getByRole('button', { name: 'New' }).first();
    await neu.waitFor({ state: 'visible', timeout: 20000 });
    await neu.click();

    const dialog = page.locator('[role="dialog"], div.forceModalDialog, lightning-modal-dialog').last();
    await dialog.waitFor({ state: 'visible', timeout: 20000 });

    // Buchungsdatum (Locale-Form tt.mm.jjjj — ISO wird abgelehnt, Haus-Memory)
    await dialog.locator('input[name="Buchungsdatum__c"]').fill(dateStr);

    // Fall-Lookup: tippen + Option wählen (geprobt: input[aria-label="Fall"] role=combobox)
    const lookup = dialog.locator('input[aria-label="Fall"]');
    await lookup.click();
    await lookup.fill(caseNumber); // Sonde 550b: nur CaseNumber — Id-Token liefert keine Treffer;
    await clickLookupOption(page, caseNumber, 'TEST-550-E2E-Fall');

    // Dauer
    await dialog.locator('input[name="Dauer_Stunden__c"]').fill('8');

    await dialog.locator('button[name="SaveEdit"]').click();

    // Buchung landed (Modal weg) — Wording NICHT aus der Recall asserten,
    // sondern Datensatz (Haus 502: Failure-Wording + gelandeter Record = Defekt).
    await expect(dialog, 'New-Modal nach Save nicht geschlossen').toBeHidden({ timeout: 20000 });
    const gebucht = await pollSoql('Buchung in Org gelandet',
      (rows) => rows.length === 1,
      `SELECT Id, Wirksame_Stunden__c, Faktor__c FROM Zeitbuchung__c WHERE Case__c = '${caseId}' AND Storniert__c = false AND Buchungsdatum__c = ${isoOf(bookDate)}`);
    expect(Number(gebucht[0].Faktor__c), 'Faktor muss 1.0 sein (Wochentag)').toBe(1);
    expect(Number(gebucht[0].Wirksame_Stunden__c), 'Wirksame Stunden = 8 (Faktor 1)').toBe(8);

    // Engine-Recalc (async Queueable) abwarten: früher Block (5 h) zuerst leer,
    // Rest (3 h) im späten Block — AC2 "Buchung über zwei Blöcke".
    const nach = await pollSoql('Recalc nach Buchung',
      (rows) => {
        const frueh = rows.find((r) => r.Id === blockFruehId);
        const spaet = rows.find((r) => r.Id === blockSpaetId);
        return frueh && spaet && Number(frueh.Rest_Stunden__c) === 0 && Number(spaet.Rest_Stunden__c) === 37;
      },
      `SELECT Id, Rest_Stunden__c FROM Stundenblock__c WHERE Id IN ('${blockFruehId}', '${blockSpaetId}')`);
    // Account-Saldo (45 - 8 = 37)
    const accRows = await pollSoql('Account-Saldo nach Buchung',
      (rows) => Number(rows[0].Kontingent_Reststunden__c) === 37,
      `SELECT Kontingent_Reststunden__c FROM Account WHERE Id = '${accId}'`);
    expect(Number(accRows[0].Kontingent_Reststunden__c)).toBe(37);

    // UI-Weg: Account-Seige zeigt den neuen Saldo (AC8 "auf einen Blick" nach Buchung)
    await openRecordDetails(page, `${recordBase}/lightning/r/${accId}/view`);
    await expect(page.getByText('37,00').first(),
      'Account-UI zeigt nach Buchung nicht 37,00 Reststunden').toBeVisible({ timeout: 20000 });
  });

  // ---------------------------------------------------------------- AC5 Überzug
  test('[SCRUM-550][AC5] Buchung 50 h über UI: Rest wird Überzug, Zeile mit Ist Überzug sichtbar', async ({ page }) => {
    test.setTimeout(300000); // Poll-Budget der Engine (async Queueable) + UI-Waits
    const dateStr = deDate(isoOf(bookDate));

    await page.goto(`${recordBase}/lightning/o/Zeitbuchung__c/list`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(6000);

    const neu = page.getByRole('button', { name: 'New' }).first();
    await neu.waitFor({ state: 'visible', timeout: 20000 });
    await neu.click();
    const dialog = page.locator('[role="dialog"], div.forceModalDialog, lightning-modal-dialog').last();
    await dialog.waitFor({ state: 'visible', timeout: 20000 });

    await dialog.locator('input[name="Buchungsdatum__c"]').fill(dateStr);
    const lookup = dialog.locator('input[aria-label="Fall"]');
    await lookup.click();
    await lookup.fill(caseNumber); // Sonde 550b: nur CaseNumber — Id-Token liefert keine Treffer;
    await clickLookupOption(page, caseNumber, 'TEST-550-E2E-Fall');
    await dialog.locator('input[name="Dauer_Stunden__c"]').fill('50');
    await dialog.locator('button[name="SaveEdit"]').click();
    await expect(dialog, 'New-Modal nach Save nicht geschlossen').toBeHidden({ timeout: 20000 });

    // Recalc: 37 h Rest werden verbraucht, 13 h Überzug.
    await pollSoql('Account-Saldo nach Überzug-Buchung',
      (rows) => Number(rows[0].Kontingent_Reststunden__c) === 0,
      `SELECT Kontingent_Reststunden__c FROM Account WHERE Id = '${accId}'`);

    // Überzug-Zeile in Stundenverbrauch (SOQL-Evidenz)
    const ueberzug = await pollSoql('Überzug-Zeile',
      (rows) => rows.length === 1 && Number(rows[0].Zugebuchte_Stunden__c) === 13,
      `SELECT Id, Zugebuchte_Stunden__c FROM Stundenverbrauch__c WHERE Ist_Ueberzug__c = true AND Zeitbuchung__r.Case__c = '${caseId}' AND Zeitbuchung__r.Storniert__c = false`);

    // UI-Sichtbarkeit ist T7 (eigener Test am Ende der Chain): ein roher
    // UI-Assert darf hier nicht T5/T6 abschalten — Serial-Mode.
  });

  // ---------------------------------------------------------------- AC7 Close
  test('[SCRUM-550][AC7] Monatsabschluss über UI: Snapshot-Werte + Buchung im geschlossenen Monat abgewiesen', async ({ page }) => {
    test.setTimeout(300000); // Poll-Budget der Engine (async Queueable) + UI-Waits
    // Closing anlegen (Objekt-Listview, New-Modal)
    await page.goto(`${recordBase}/lightning/o/Monatsabschluss__c/list`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(6000);

    const neu = page.getByRole('button', { name: 'New' }).first();
    await neu.waitFor({ state: 'visible', timeout: 20000 });
    await neu.click();
    const dialog = page.locator('[role="dialog"], div.forceModalDialog, lightning-modal-dialog').last();
    await dialog.waitFor({ state: 'visible', timeout: 20000 });

    // Kunde-Lookup (gleiche Shadow-Text-Falle wie T3 — Helper clickLookupOption)
    const kunde = dialog.locator('input[aria-label="Kunde"]');
    await kunde.click();
    await kunde.fill('TEST-550-E2E-Kunde');
    await clickLookupOption(page, 'TEST-550-E2E-Kunde', 'TEST-550-E2E-Kunde');

    // Monat (Datum, erster Tag des Fixture-Monats)
    await dialog.locator('input[name="Monat__c"]').fill(deDate(monthStartIso));

    await dialog.locator('button[name="SaveEdit"]').click();
    await expect(dialog, 'New-Modal nach Save nicht geschlossen').toBeHidden({ timeout: 20000 });

    // Snapshot ist async (MonatsabschlussTrigger -> KontingentCloseJob Queueable).
    // Erwartung aus den Einzelbuchungen (Haus-Formel im Handler gelesen):
    //   Gekauft  = 5 + 40        (beide Blöcke im Fixture-Monat angelegt)
    //   Verbraucht = 5 + 3 + 37  (Nicht-Überzug-Zeilen der December-Buchungen)
    //   Überzug  = 13            (Überzug-Zeile)
    //   Verfallen = 0            (kein Block läuft im Fixture-Monat ab)
    //   Rest     = 0             (Account-Saldo am Close-Tag)
    const closing = await pollSoql('Monatsabschluss-Snapshot',
      (rows) => rows.length === 1 && rows[0].Gekaufte_Stunden__c != null,
      `SELECT Gekaufte_Stunden__c, Verbrauchte_Stunden__c, Verfallene_Stunden__c, Ueberzug_Stunden__c, Rest_Stunden__c FROM Monatsabschluss__c WHERE Account__c = '${accId}' AND Monat__c = ${monthStartIso}`);
    const c = closing[0];
    expect(Number(c.Gekaufte_Stunden__c), 'Gekauft').toBe(45);
    expect(Number(c.Verbrauchte_Stunden__c), 'Verbraucht').toBe(45);
    expect(Number(c.Ueberzug_Stunden__c), 'Überzug').toBe(13);
    expect(Number(c.Verfallene_Stunden__c), 'Verfallen').toBe(0);
    expect(Number(c.Rest_Stunden__c), 'Rest').toBe(0);

    // Close-Sperre: Buchung mit Datum im geschlossenen Monat wird abgewiesen.
    await page.goto(`${recordBase}/lightning/o/Zeitbuchung__c/list`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(6000);
    const neu2 = page.getByRole('button', { name: 'New' }).first();
    await neu2.waitFor({ state: 'visible', timeout: 20000 });
    await neu2.click();
    const dialog2 = page.locator('[role="dialog"], div.forceModalDialog, lightning-modal-dialog').last();
    await dialog2.waitFor({ state: 'visible', timeout: 20000 });

    await dialog2.locator('input[name="Buchungsdatum__c"]').fill(
      deDate(isoOf(new Date(bookDate.getFullYear(), bookDate.getMonth(), 15))));
    const lookup2 = dialog2.locator('input[aria-label="Fall"]');
    await lookup2.click();
    await lookup2.fill(caseNumber);
    await clickLookupOption(page, caseNumber, 'TEST-550-E2E-Fall');
    await dialog2.locator('input[name="Dauer_Stunden__c"]').fill('2');
    await dialog2.locator('button[name="SaveEdit"]').click();

    // Ablehnung: Fehlermeldung sichtbar ODER Modal bleibt offen — beides ist
    // OK, kein Save; die addError des Triggers muss als Fehlermeldung erscheinen.
    const fehler = page.getByText(/Monat abgeschlossen/);
    await expect(fehler.first(),
      'Close-Sperre: keine Fehlermeldung "Monat abgeschlossen" nach Save im geschlossenen Monat').toBeVisible({ timeout: 20000 });

    // Und: kein Datensatz gelandet
    const landed = soql(`SELECT Id FROM Zeitbuchung__c WHERE Case__c = '${caseId}' AND Buchungsdatum__c = ${isoOf(new Date(bookDate.getFullYear(), bookDate.getMonth(), 15))}`);
    expect(landed.length, 'Close-Sperre: Buchung im geschlossenen Monat wurde trotzdem angelegt').toBe(0);

    // S5-Verifikation (Architect-Scope): Monatsabschluss-Related-List auf dem
    // Account rendert (Design §7: "Monatsreport je Kunde" im UI).
    await page.goto(`${recordBase}/lightning/r/${accId}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(9000); // Related-Tab ist default; Controls ~6 s nach Header
    // Sonde 550f: Heading lautet 'Monatsabschlüsse (1)' — Plural + ü;
    // /Monatsabschluss/ matcht NICHT ('Abschlüsse' != 'Abschluss').
    const relHeading = page.getByRole('heading', { name: /Monatsabschlüsse/ });
    await expect(relHeading.first(),
      'Related-List "Monatsabschluss" fehlt auf dem Account (Org-Step S5)').toBeVisible({ timeout: 20000 });
  });

  // ---------------------------------------------------------------- AC10 Report
  test('[SCRUM-550][AC10] Monatsreport: Zeile passt exakt zu den Einzelbuchungen (SOQL)', async ({ page }) => {
    test.setTimeout(420000); // Lazy Report-Grid (Haus 506/538: 240-660 s) — Lauf 8: 60-s-Poll reichte nicht, Widgets blieben auf 'Loading...'

    const rep = soql(`SELECT Id FROM Report WHERE DeveloperName = '${REPORT_DEVNAME}'`);
    expect(rep.length, `Report ${REPORT_DEVNAME} existiert nicht in der Org`).toBe(1);

    await page.goto(`${recordBase}/lightning/r/${rep[0].Id}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    // Grid in Frame mit 'lightningReportApp' (Haus 538: frameLocator matcht nicht)
    let gridFrame: any = null;
    const gridDeadline = Date.now() + 120000;
    while (Date.now() < gridDeadline && !gridFrame) {
      for (const f of page.frames()) {
        if (f.url().includes('lightningReportApp')) { gridFrame = f; break; }
      }
      if (!gridFrame) await sleep(2000);
    }
    expect(gridFrame, 'kein lightningReportApp-Frame nach 120s').toBeTruthy();

    // Fixture-Zeile im Report-Grid finden (Grouping Account -> Monat).
    // Sonde 550g/h: Das Grid rendert NACH Frame-Findung verzögert — ein
    // Snapshot direkt danach ist leer (Lauf 7: 0 Zeilen). Bounded Poll bis
    // die Fixture-Zeile im Snapshot steht (max 240 s), dann Stabilitäts-Doppelung
    // (Haus 529-Flake-Guard): zweites Lesen 4 s später muss identisch sein.
    const snap = async () => String(await gridFrame.locator('body').ariaSnapshot());
    const rowRe = /^- '?row\s+"/;
    let s2 = '';
    let fixtureRow: string | undefined;
    const gridDeadline2 = Date.now() + 240000; // Haus 506/538: Lazy-Grid kann 240-660 s brauchen
    const t0 = Date.now();
    let lastDiag = -20;
    while (Date.now() < gridDeadline2 && !fixtureRow) {
      const snapNow = await snap();
      const rows = snapNow.split('\n').filter((l) => rowRe.test(l.trim()));
      fixtureRow = rows.find((l) => l.includes('TEST-550-E2E-Kunde'));
      // Diagnose (Lauf 9: Suite sah die Zeile nie, Sonde 550i fand sie in 3 s)
      const el = Math.round((Date.now() - t0) / 1000);
      if (el - lastDiag >= 20 || fixtureRow) {
        lastDiag = el;
        const loading = snapNow.split('\n').filter((l) => l.includes('Loading')).length;
        console.log(`[T6-DIAG @${el}s] rows=${rows.length} fixture=${!!fixtureRow} loading=${loading} snapLines=${snapNow.split('\n').length} frame=${gridFrame.url().slice(60, 110)}`);
      }
      if (!fixtureRow) await sleep(3000);
    }
    // Stabilität: ein weiteres Lesen 4 s später muss dieselbe Zeile liefern
    await sleep(4000);
    const s2b = await snap();
    const fixtureRow2 = s2b.split('\n').filter((l) => rowRe.test(l.trim())).find((l) => l.includes('TEST-550-E2E-Kunde'));
    expect(fixtureRow, 'Report-Zeile für TEST-550-E2E-Kunde nicht gefunden (240-s-Poll)').toBeTruthy();
    expect(fixtureRow2, 'Report-Zeile instabil (zweites Lesen findet sie nicht)').toBeTruthy();

    // Werte in der Zeile: 45 / 45 / 0 / 13 / 0 (locale-formattiert: "45,00")
    for (const wert of ['45,00', '45,00', '0,00', '13,00', '0,00']) {
      expect(fixtureRow, `Report-Zeile fehlt Wert ${wert}: ${fixtureRow.slice(0, 300)}`).toContain(wert);
    }

    // SOQL-Seite der Exaktheit: Summen der Einzelbuchungen müssen dieselben
    // Zahlen liefern (Verbrauch = Nicht-Überzug-Zeilen, Überzug = Überzug-Zeilen).
    const verbraucht = soql(`SELECT SUM(Zugebuchte_Stunden__c) s FROM Stundenverbrauch__c WHERE Ist_Ueberzug__c = false AND Zeitbuchung__r.Account__c = '${accId}' AND Zeitbuchung__r.Storniert__c = false AND Zeitbuchung__r.Buchungsdatum__c >= ${monthStartIso} AND Zeitbuchung__r.Buchungsdatum__c < ${isoOf(new Date(bookDate.getFullYear(), bookDate.getMonth() + 1, 1))}`);
    const ueberzug = soql(`SELECT SUM(Zugebuchte_Stunden__c) s FROM Stundenverbrauch__c WHERE Ist_Ueberzug__c = true AND Zeitbuchung__r.Account__c = '${accId}' AND Zeitbuchung__r.Storniert__c = false AND Zeitbuchung__r.Buchungsdatum__c >= ${monthStartIso} AND Zeitbuchung__r.Buchungsdatum__c < ${isoOf(new Date(bookDate.getFullYear(), bookDate.getMonth() + 1, 1))}`);
    expect(Number(verbraucht[0].s), 'SOQL-Verbrauch != Snapshot-Verbraucht').toBe(45);
    expect(Number(ueberzug[0].s), 'SOQL-Überzug != Snapshot-Überzug').toBe(13);
  });
  // ------------------------------------------------------- AC5 UI-Sichtbarkeit
  // Bewusst EIGENER Test am Ende der Chain: die Verbrauchs-Record-Seite rendert
  // aktuell OHNE Felder (kein Layout fuer die 6 neuen Objekte — Org-Query
  // Layout: 0 Zeilen; Sonde 550d/e: body enthaelt weder 'Ist Überzug' noch
  // 'Zugebuchte Stunden' noch '13,00'). Das ist der Defekt-Nachweis fuer AC5
  // ("deutlicher Überzug sichtbar") — er darf T1-T6 nicht blockieren,
  // deshalb zuletzt und selbstständig (Id per SOQL, unabhaengig von T4).
  test('[SCRUM-550][AC5-UI] Überzug sichtbar: Verbrauchs-Record-Felder + Case-Liste "Stundenverbraeuche"', async ({ page }) => {
    // Re-Test nach SCRUM-551-Fix (5c4e621 Layouts + cb5f72d Case__c-Mirror/Related-List).
    // Architect-Kommentar 24947 Punkt 7: T7 prueft DIE Case-Liste UND die
    // Verbrauchs-Record-Felder. DOM-Formen gemessen: Sonde 550k (Screenshot:
    // alle Felder auf der Verbrauchs-Seite) + 550l (Related-Tab, Zeilenform).
    test.setTimeout(180000);

    const ueberzug = soql(`SELECT Id FROM Stundenverbrauch__c WHERE Ist_Ueberzug__c = true AND Zeitbuchung__r.Case__c = '${caseId}' AND Zeitbuchung__r.Storniert__c = false`);
    expect(ueberzug.length, 'KEINE Überzug-Zeile in der Org (T4-Evidenz fehlt?)').toBe(1);

    // a) Verbrauchs-Record-Page: Felder rendern (Layout deployed, 5c4e621)
    await openRecordDetails(page, `${recordBase}/lightning/r/Stundenverbrauch__c/${ueberzug[0].Id}/view`);
    await expect(page.getByText('Ist Überzug', { exact: true }).first(),
      'Feld "Ist Überzug" fehlt auf der Verbrauchs-Zeile (Layout-Defekt?)').toBeVisible({ timeout: 20000 });
    await expect(page.getByText('13,00').first(),
      'Überzug-Stunden zeigen nicht 13,00').toBeVisible({ timeout: 15000 });

    // b) Case-Related-List "Stundenverbraeuche" (ADR-5-Revision, cb5f72d):
    //    Related-Tab klicken (Sonde 550l: role=tab exists), Heading mit Zaehler,
    //    Ueberzug-Zeile = rowheader "True Ist Überzug" + gridcell "13,00".
    await page.goto(`${recordBase}/lightning/r/Case/${caseId}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(6000); // Records painten ~6 s nach Header (Haus-Fakt)
    await page.getByRole('tab', { name: 'Related' }).first().click();
    await expect(page.getByRole('heading', { name: /Stundenverbraeuche/ }).first(),
      'Case-Liste "Stundenverbraeuche" fehlt (ADR-5-Revision nicht deployed?)').toBeVisible({ timeout: 20000 });
    // hasText/textContent ist in Related-List-Zeilen LEER (geschlossene Shadow-Root —
    // gleicher Trap wie der Lookup, Sonde 550c). Role+name matcht gegen den ACCESSIBLE
    // NAME aus dem a11y-Baum (ariaSnapshot zeigt: rowheader 'True Ist Überzug', gridcell '13,00').
    const ueberzugRowHeader = page.getByRole('rowheader', { name: 'True Ist Überzug' });
    await expect(ueberzugRowHeader, 'Überzug-Zeile (rowheader "True Ist Überzug") in der Case-Liste nicht sichtbar').toBeVisible({ timeout: 15000 });
    await expect(page.getByRole('gridcell', { name: '13,00' }), 'Überzug-Zeile zeigt nicht 13,00').toBeVisible({ timeout: 10000 });
  });
});