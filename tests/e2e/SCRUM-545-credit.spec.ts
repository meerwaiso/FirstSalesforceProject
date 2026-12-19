import { test, expect, type Page } from '@playwright/test';
import { execSync } from 'node:child_process';
import path from 'node:path';
import { openRecordDetails, expectFieldVisible } from './record-page';

/**
 * [SCRUM-545] Credit-Limit-Check vor dem Angebotsabschluss — UI-Tests.
 *
 * Abgedeckt hier (User-facing Kern):
 *   AC7  Listenansicht "Kreditueberschreitende Chancen": genau die offenen späten
 *        Deals mit Betragsüberschreitung, fünf Spalten, Werte = Org-Daten.
 *   AC1  Angebot eines Kunden OHNE Kreditlimit zeigt "unbeschränkt".
 *        (Abschluss ohne Freigabe bei fehlendem Limit: SCRUM545CreditGateTest
 *        testCloseWon_noCreditLimit_unlimitedPasses — Apex, AC-logisch.)
 *   AC2  Won-Abschluss über dem verfügbaren Kredit wird mit der exakten Meldung
 *        blockiert; Stage bleibt unverändert.
 *   AC3  Nach Finance-Freigabe (Kennzeichen per Apex-Update im Finance-PS-Kontext,
 *        Trigger-Snapshot per SOQL-Readback) ist der Abschluss möglich.
 * Abgedeckt durch Apex (SCRUM545CreditGateTest 7/7, SCRUM545CreditFlsTest 3/3,
 * eigener Lauf 2026-12-19): AC1-Formel, AC4 Snapshot-Invalidierung, AC5 FLS
 * positiv/negativ (System.runAs — Org hat 2 Lizenzen, beide SysAdm, Haus 4c),
 * AC8 Bestandsschutz. AC6: Feldhistorisierungsschalter gemessen (Tooling),
 * UI-Oberfläche fehlt -> Defect, siehe Ticket.
 *
 * DOM-Formen (geprobt 2026-12-19, scratch/probe545-*.js — nicht geraten):
 *   - List View = grid mit dem Namen des Views-Labels; row 0 = Header-Zeile;
 *     columnheader/th hat Höhe 0 -> sichtbarkeitsbeweis ist der Sort-Button.
 *   - Stage-Inline-Edit: "Edit Stage"-Button -> getByLabel('Stage', exact) count=2
 *     ([0]=BUTTON combobox, [1]=DIV listbox) -> Combobox klicken ->
 *     option "Closed Won" (exact) count=1 (Path-Listbox führt nur "Closed"-Kategorie).
 *   - VR-Fehler: Error-Dialog mit wörtlichem Meldungstext + "Close error dialog"-Button;
 *     kein role=alert, kein .slds-toast.
 *
 * Seed/Cleanup: tests/e2e/scr545-e2e-{seed,clean}.apex via sf apex run --file.
 * Der Seed sweeppt AAA-SCRUM545% vor dem Insert (re-run-fähig, Haus 497).
 */

const LIST_VIEW_URL = '/lightning/o/Opportunity/list?filterName=Kreditueberschreitende_Chancen';
const GRID_NAME = 'Kreditueberschreitende Chancen';
const ACC2_MSG_1 = 'Der Betrag überschreitet den verfügbaren Kredit';
const ACC2_MSG_2 = 'Finance muss das Angebot freigeben.';
const ACC6_MSG = 'Der Betrag überschreitet den verfügbaren Kredit. Finance muss das Angebot freigeben.';

const NAME_KUNDE = 'AAA-SCRUM545-E2E-KUNDE';
const NAME_UNLIMITED = 'AAA-SCRUM545-E2E-UNLIMITED';
const NAME_BLOCK = 'AAA-SCRUM545-E2E-BLOCK';
const NAME_FREIGABE = 'AAA-SCRUM545-E2E-FREIGABE';
const NAME_UNTER = 'AAA-SCRUM545-E2E-UNTERLIMIT';
const NAME_FRUH = 'AAA-SCRUM545-E2E-FRUHPHASE';
const NAME_UNBESCHRAENKT = 'AAA-SCRUM545-E2E-UNBESCHRAENKT';

function sfJson(command: string): any {
  const raw = execSync(command, { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}

function sfQuery(soql: string): any {
  // SOQL-Literale single-quoted; der Query-String geht als ein Argument.
  return sfJson(`sf data query --target-org Test-Org --json -q ${JSON.stringify(soql)}`).result;
}

function sfApexFile(file: string): void {
  execSync(`sf apex run --target-org Test-Org --file ${path.join(__dirname, file)}`, {
    encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'],
  });
}

/** List View öffnen; Grid + alle fünf geforderten Sort-Buttons warten (th hat Höhe 0). */
async function openCreditListView(page: Page) {
  await page.goto(LIST_VIEW_URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  await page.getByRole('grid', { name: GRID_NAME }).waitFor({ state: 'visible', timeout: 60000 });
  for (const label of ['Account Name', 'Opportunity Owner Alias', 'Amount',
                       'Verfuegbarer Kredit', 'Kreditdifferenz']) {
    await page.getByRole('button', { name: `Sort by: ${label}` }).first()
      .waitFor({ state: 'visible', timeout: 30000 });
  }
}

/** Guidance-Dialog (Haus 464/515): Titel variiert — breiter Matcher, vor Record-Buttons. */
async function dismissGuidance(page: Page) {
  const dlg = page.getByRole('dialog', { name: /Try the new/i });
  if (await dlg.count()) {
    await dlg.getByRole('button').first().click({ timeout: 5000 }).catch(() => {});
    await page.waitForTimeout(500);
  }
}

/** Stage-Picklist per Inline-Edit auf einen Wert setzen (Formen s. Kopfkommentar). */
async function setStage(page: Page, optionName: string) {
  await page.getByRole('button', { name: 'Edit Stage' }).first().click();
  await page.waitForTimeout(800);
  const combo = page.getByLabel('Stage', { exact: true }).nth(0); // BUTTON combobox
  await combo.click();
  const option = page.getByRole('option', { name: optionName, exact: true });
  await expect(option, `Stage-Option "${optionName}" nicht gefunden`).toHaveCount(1, { timeout: 15000 });
  await option.click();
  await page.waitForTimeout(500);
}

async function clickSave(page: Page) {
  const save = page.getByRole('button', { name: 'Save' });
  await expect(save, 'Save-Button nach Inline-Edit nicht sichtbar').toHaveCount(1, { timeout: 15000 });
  await save.click();
}

let ids: Record<string, string> = {};

test.beforeAll(() => {
  sfApexFile('scr545-e2e-seed.apex');
  const opps = sfQuery(
    `SELECT Id, Name FROM Opportunity WHERE Name LIKE 'AAA-SCRUM545-E2E-%'`).records;
  if (opps.length !== 5) {
    throw new Error(`Seed unvollständig: ${opps.length}/5 Fixtures — ${JSON.stringify(opps.map((o: any) => o.Name))}`);
  }
  const accs = sfQuery(`SELECT Id, Name, Credit_Limit__c FROM Account WHERE Name LIKE 'AAA-SCRUM545-E2E-%'`).records;
  if (accs.length !== 2) throw new Error(`Seed: ${accs.length}/2 Account-Fixtures`);
  const unlimited = accs.find((a: any) => a.Name === NAME_UNLIMITED);
  if (unlimited.Credit_Limit__c !== null && unlimited.Credit_Limit__c !== undefined) {
    throw new Error(`AC1-Prämisse verletzt: ${NAME_UNLIMITED} hat ein Kreditlimit (${unlimited.Credit_Limit__c})`);
  }
  for (const o of opps) ids[o.Name] = o.Id;
});

test.afterAll(() => {
  try {
    sfApexFile('scr545-e2e-clean.apex');
    const left = sfQuery(`SELECT COUNT() FROM Opportunity WHERE Name LIKE 'AAA-SCRUM545%'`).totalSize;
    const leftAcc = sfQuery(`SELECT COUNT() FROM Account WHERE Name LIKE 'AAA-SCRUM545%'`).totalSize;
    if (left !== 0 || leftAcc !== 0) {
      console.warn(`[SCRUM-545] Cleanup unvollständig: ${left} Opps, ${leftAcc} Accounts übrig`);
    }
  } catch (e: any) {
    console.warn(`[SCRUM-545] Cleanup-Fehler: ${e.message}`);
  }
});

test.describe('SCRUM-545 Credit-Limit-Gate', () => {
  test.setTimeout(180000);

  test('AC7 — Liste zeigt genau die überschreitenden offenen späten Deals, fünf Spalten', async ({ page }) => {
    await openCreditListView(page);

    // Erwartete Menge aus den Org-Daten (gleiche Filter wie die View):
    const expected = sfQuery(
      `SELECT COUNT() FROM Opportunity WHERE StageName IN ('Proposal/Price Quote','Negotiation/Review') AND Credit_Difference__c > 0`
    ).totalSize;
    expect(expected, 'SOQL-Erwartungsmenge ist 0 — Fixtures oder Filter-Logik defekt').toBeGreaterThan(0);

    const grid = page.getByRole('grid', { name: GRID_NAME });
    const rows = grid.getByRole('row');
    // Header-Zeile ist row 0; der Header own-Text trägt "Select N item(s)".
    const headerSnap = await rows.nth(0).ariaSnapshot();
    const stated = Number(headerSnap.replace(/\s+/g, ' ').match(/Select (\d+) items?/)?.[1] ?? '-1');
    expect(stated, `Header zählt "${stated}" statt ${expected} — View-Filter weicht von den Org-Daten ab`).toBe(expected);

    const dataRowCount = await rows.count() - 1;
    expect(dataRowCount, `gerenderte Datenzeilen ${dataRowCount} ≠ Header-Count ${expected}`).toBe(expected);

    // BLOCK-Zeile: alle fünf geforderten Werte = Org-Daten.
    // CLI gibt Relationship-Felder NESTED zurueck (records[0].Owner.Alias), flach nur als Fallback.
    const ownRec = sfQuery(
      `SELECT Owner.Alias FROM Opportunity WHERE Id = '${ids[NAME_BLOCK]}'`).records[0];
    const ownerAlias = ownRec.Owner?.Alias ?? ownRec['Owner.Alias'];
    expect(ownerAlias, 'Owner.Alias aus SOQL nicht lesbar').toBeTruthy();
    const blockRow = rows.filter({ has: page.getByRole('link', { name: NAME_BLOCK, exact: true }) });
    await expect(blockRow, `Zeile ${NAME_BLOCK} nicht in der View`).toHaveCount(1);
    const cell = async (labelRe: RegExp) => {
      const c = blockRow.first().getByRole('gridcell', { name: labelRe });
      await expect(c, `Zelle ${labelRe} in Zeile ${NAME_BLOCK}`).toHaveCount(1, { timeout: 15000 });
      return (await c.innerText()).replace(/\s+/g, ' ');
    };
    expect(await cell(/Account Name/)).toContain(NAME_KUNDE);
    expect(await cell(/Opportunity Owner Alias/)).toContain(String(ownerAlias));
    expect(await cell(/Amount/)).toContain('50.000,00');
    expect(await cell(/Verfuegbarer Kredit/)).toContain('40000');
    expect(await cell(/Kreditdifferenz/)).toContain('10.000,00');

    // Negativ-Kontrollen dürfen nicht in der Liste stehen.
    for (const name of [NAME_UNTER, NAME_FRUH, NAME_UNBESCHRAENKT]) {
      await expect(grid.getByRole('link', { name, exact: true }),
        `${name} darf nicht in der Liste stehen`).toHaveCount(0);
    }
    // FREIGABE-Fixture (Negotiation/Review, über Limit, offen) gehört hinein.
    await expect(grid.getByRole('link', { name: NAME_FREIGABE, exact: true }),
      `${NAME_FREIGABE} muss in der Liste stehen`).toHaveCount(1);
  });

  test('AC1 — Angebot ohne Kreditlimit zeigt "unbeschränkt"', async ({ page }) => {
    await openRecordDetails(page, `/lightning/r/${ids[NAME_UNBESCHRAENKT]}/view`);
    await dismissGuidance(page);
    await expectFieldVisible(page, 'Verfuegbarer Kredit');
    await expect(page.getByText(/unbeschränkt/).first(),
      'Available_Credit_Display__c zeigt nicht "unbeschränkt"').toBeVisible({ timeout: 15000 });
  });

  test('AC2 — Won über dem verfügbaren Kredit wird mit exakter Meldung blockiert', async ({ page }) => {
    await openRecordDetails(page, `/lightning/r/${ids[NAME_BLOCK]}/view`);
    await dismissGuidance(page);
    await setStage(page, 'Closed Won');
    await clickSave(page);
    await expect(page.getByText(ACC6_MSG).first(),
      'VR-Fehlermeldung (exakter Wortlaut) nicht gerendert').toBeVisible({ timeout: 20000 });
    // Fehlerdialog schließen, Edit-Modus verlassen.
    await page.getByRole('button', { name: 'Close error dialog' }).first().click({ timeout: 10000 }).catch(() => {});
    await page.keyboard.press('Escape');
    // Blockiert heißt: Stage unverändert (SOQL-Readback, nicht UI-Text).
    const stage = sfQuery(`SELECT StageName FROM Opportunity WHERE Id = '${ids[NAME_BLOCK]}'`).records[0].StageName;
    expect(stage, 'Stage wurde trotz Blockade geändert').toBe('Proposal/Price Quote');
  });

  test('AC3 — Nach Finance-Freigabe ist der Abschluss möglich', async ({ page }) => {
    // Finance-Aktion: Kennzeichen setzen (CLI-User trägt SCRUM545_Finance_Credit;
    // Anon-Apex respektiert User-FLS). Trigger-Snapshot mitlesen.
    execSync(
      `sf data update record --target-org Test-Org -s Opportunity -i ${ids[NAME_FREIGABE]} -v "Credit_Approved__c=true" --json`,
      { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] }
    );
    const snap = sfQuery(
      `SELECT Credit_Approved__c, Credit_Approved_Amount__c FROM Opportunity WHERE Id = '${ids[NAME_FREIGABE]}'`
    ).records[0];
    expect(snap.Credit_Approved__c, 'Kennzeichen nach Finance-Update nicht gesetzt').toBe(true);
    expect(Number(snap.Credit_Approved_Amount__c),
      'Trigger hat keinen Snapshot gesetzt (Credit_Approved_Amount__c)').toBe(50000);

    // Rep schließt ab — jetzt ohne Blockade.
    await openRecordDetails(page, `/lightning/r/${ids[NAME_FREIGABE]}/view`);
    await dismissGuidance(page);
    await setStage(page, 'Closed Won');
    await clickSave(page);
    await expect(page.getByText(/überschreitet den verfügbaren Kredit/),
      'Gate blockiert trotz Freigabe').toHaveCount(0, { timeout: 20000 });
    const stage = sfQuery(`SELECT StageName FROM Opportunity WHERE Id = '${ids[NAME_FREIGABE]}'`).records[0].StageName;
    expect(stage, 'Abschluss nach Freigabe nicht durchgängig').toBe('Closed Won');
  });
});