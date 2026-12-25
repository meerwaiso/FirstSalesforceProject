import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';

/**
 * SCRUM-564 — Product Recall: E2E-Verifikation in Test-Org (Tester-Agent).
 *
 * UI-Abdeckung hier:
 *  - AC11 Gefahren-Hinweis: Account-Record (mit seededem Danger-Flag) zeigt das
 *    Layout-Feld „Gefaehrlicher Recall aktiv" im Details-Tab. Die FLAG-BERECHNUNG
 *    (Approved-Gefahr-Recall => true, Close => false) ist Apex-abgedeckt
 *    (SCRUM564RecallCoreTest.dangerFlag_onDuringGefahrRecall_offAfterClose);
 *    dieser Test beweist die UI-Sichtbarkeit des Hinweis-Feldes.
 *  - AC14 Immutabilität (UI-Sichtbarkeit): Recall_Contact__c- und
 *    Recall_Resolution__c-Record — Eintrag sichtbar, Edit-Versuch wird
 *    abgelehnt (SOQL-Readback: Wert unverändert, Originaltext bleibt).
 *    Delete-Ablehnung + Korrektur-Pfad: SCRUM564ImmutabilityTest (Apex).
 *
 * NICHT per UI prüfbar in Test-Org (dokumentiert, Haus 445/561):
 *  - AC15 UI-Negativtests: 2 Lizenzen, beide User tragen alle PS — Negativ-
 *    Nachweis = Apex-runAs (SCRUM564FlsTest, eigener Lauf 25.12.: 4/4 Pass).
 *  - AC12/AC13 (caseRecallPanel / recallOverview): LWCs deployed, aber die
 *    FlexiPage-Platzierung ist ein offene Org-Step (Developer) — bis dahin
 *    eigene Zeile im Report, niemals PASS.
 *
 * Fixtures: tests/e2e/scr564-e2e-seed.apex (idempotent, Prefix TEST-564).
 * RCT/RRS sind immutabel (AC14) — sie können NICHT gelöscht werden, daher
 * idempotenter Seed statt delete-and-recreate.
 *
 * Auth: frontdoor.jsp-Exchange in globalSetup (tests/e2e/auth.setup.ts),
 * storageState — KEIN Login-Formular-Fill, KEIN sid-Cookie (Pflicht-Regel).
 * Kein networkidle auf Lightning (verboten) — domcontentloaded + Pollen.
 */

const ORG = 'Test-Org';
const SEED_FILE = 'tests/e2e/scr564-e2e-seed.apex';

function shellJson(out: string): any {
  const clean = out.replace(/\uFEFF/g, '').replace(/\u001b\[[0-9;]*[A-Za-z]/g, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 200)}`);
  return JSON.parse(clean.slice(start, end + 1));
}

function soql(query: string): any[] {
  const out = execSync(
    `sf data query -o ${ORG} --query "${query.replace(/"/g, '\\"')}" --json`,
    { encoding: 'utf-8', timeout: 120000, env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' } }
  );
  return shellJson(out).result.records;
}

type Fixture = {
  accountId: string; flag: boolean;
  recallId: string; recallStatus: string; recallSeverity: string;
  rctId: string; rctStatement: string;
  rrsId: string; rrsNotes: string;
};

test.beforeAll(async () => {
  execSync(`sf apex run -o ${ORG} -f ${SEED_FILE}`, {
    encoding: 'utf-8', timeout: 240000, stdio: ['ignore', 'ignore', 'pipe'],
  });
});

test.describe('SCRUM-564 Product Recall E2E', () => {
  let fx: Fixture;

  test.beforeEach(async () => {
    const acc = soql(`SELECT Id, Gefaehrlicher_Recall_Aktiv__c FROM Account WHERE Name = 'TEST-564 E2E Kunde'`);
    expect(acc.length, 'Account-Fixture fehlt nach Seed').toBe(1);
    const rec = soql(`SELECT Id, Status__c, Severity__c FROM Recall__c WHERE Id IN (SELECT Recall__c FROM Recall_Customer__c WHERE Account__c = '${acc[0].Id}')`);
    expect(rec.length >= 1, 'Recall-Fixture fehlt nach Seed').toBeTruthy();
    const rcu = soql(`SELECT Id FROM Recall_Customer__c WHERE Account__c = '${acc[0].Id}'`);
    const rct = soql(`SELECT Id, Statement__c FROM Recall_Contact__c WHERE Recall_Customer__c = '${rcu[0].Id}'`);
    expect(rct.length, 'Contact-Fixture fehlt nach Seed').toBe(1);
    const adp = soql(`SELECT Id FROM Affected_Device__c WHERE Account__c = '${acc[0].Id}'`);
    const rrs = soql(`SELECT Id, Notes__c FROM Recall_Resolution__c WHERE Affected_Device__c = '${adp[0].Id}'`);
    expect(rrs.length, 'Resolution-Fixture fehlt nach Seed').toBe(1);
    fx = {
      accountId: acc[0].Id, flag: acc[0].Gefaehrlicher_Recall_Aktiv__c === true,
      recallId: rec[0].Id, recallStatus: rec[0].Status__c, recallSeverity: rec[0].Severity__c,
      rctId: rct[0].Id, rctStatement: rct[0].Statement__c,
      rrsId: rrs[0].Id, rrsNotes: rrs[0].Notes__c,
    };
  });

  test('[AC11] Account zeigt Gefahren-Hinweis-Feld (Gefaehrlicher Recall aktiv)', async ({ page }) => {
    test.setTimeout(180000);
    // Seed-Bedingung: Flag ist in der Org true (Berechnung selbst: CoreTest).
    expect(fx.flag, 'Account-Flag muss gefeut sein damit der Hinweis sichtbar sein soll').toBe(true);
    expect(fx.recallSeverity, 'Fixture-Recall muss Gefahr-fuer-Personen sein').toBe('Gefahr_fuer_Personen');

    await page.goto(`/lightning/r/Account/${fx.accountId}/view`, { waitUntil: 'domcontentloaded' });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    // Custom-Felder liegen im Details-Tab (Haus 4b: Related ist default aktiv).
    const details = page.getByRole('tab', { name: 'Details' });
    await expect(details, 'Details-Tab muss existieren').toBeVisible({ timeout: 30000 });
    await details.click();
    await page.waitForTimeout(2500);

    // Verifiziertes Feld-Label (field-meta.xml: "Gefaehrlicher Recall aktiv").
    const flagLabel = page.getByText(/Gefaehrlicher Recall aktiv/i).first();
    await expect(flagLabel, 'Gefahren-Hinweis-Feld muss auf der Account-Seite sichtbar sein').toBeVisible({ timeout: 30000 });
  });

  test('[AC14] Contact-Eintrag ist immutabel: Edit-Versuch wird abgelehnt, Wert bleibt', async ({ page }) => {
    test.setTimeout(240000);
    await page.goto(`/lightning/r/Recall_Contact__c/${fx.rctId}/view`, { waitUntil: 'domcontentloaded' });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    // Der Eintrag ist sichtbar (Audit: man muss sehen können, wer was erfasst hat).
    const details = page.getByRole('tab', { name: 'Details' });
    if (await details.isVisible().catch(() => false)) { await details.click(); await page.waitForTimeout(2000); }
    await expect(page.getByText(/TEST-564 E2E Erstkontakt/i).first(),
      'Contact-Eintrag (Statement) muss auf der Record-Page sichtbar sein').toBeVisible({ timeout: 30000 });

    // Edit-Versuch: Felix-Edit-Button oeffnen (Probe: "Edit Customer statement" —
    // es gibt KEINEN Record-Level-Edit-Button auf dieser Seite, gemessen),
    // Aendern, Speichern.
    const edit = page.getByRole('button', { name: 'Edit Customer statement' });
    await expect(edit, 'Feld-Edit-Button fuer Statement muss vorhanden sein').toBeVisible({ timeout: 30000 });
    await edit.click();
    // LongTextArea rendert als textarea OHNE name-Attribut (gemessen, SCRUM-506-Variante):
    // Locator = textarea, Richtigkeit gegen den Inhalt verifiziert.
    const stmtInput = page.locator('textarea').first();
    await expect(stmtInput, 'Statement-Textarea muss im Edit-Modus erreichbar sein').toBeVisible({ timeout: 30000 });
    expect(await stmtInput.inputValue(), 'Richtiges Feld erwischt: Textarea traegt den Original-Statement').toContain('TEST-564 E2E Erstkontakt');
    await stmtInput.fill('TEST-564 MUTATED — dieser Wert darf NICHT persistieren');
    const save = page.getByRole('button', { name: 'Save', exact: true }).first();
    await expect(save, 'Save-Button muss erscheinen').toBeVisible({ timeout: 15000 });
    await save.click();
    await page.waitForTimeout(4000);

    // Falsifizierbarer Kern: die Änderung hat NICHT persistiert.
    const after = soql(`SELECT Statement__c FROM Recall_Contact__c WHERE Id = '${fx.rctId}'`);
    expect(after[0].Statement__c, 'Immutabilität: Edit-Versuch darf den Wert NICHT ändern').toBe(fx.rctStatement);

    // Reload: Originaltext bleibt sichtbar.
    await page.goto(`/lightning/r/Recall_Contact__c/${fx.rctId}/view`, { waitUntil: 'domcontentloaded' });
    await page.waitForTimeout(3000);
    if (await details.isVisible().catch(() => false)) { await details.click(); await page.waitForTimeout(2000); }
    await expect(page.getByText(/TEST-564 E2E Erstkontakt/i).first(),
      'Nach Edit-Versuch bleibt der Original-Eintrag sichtbar').toBeVisible({ timeout: 30000 });
  });

  test('[AC14] Resolution-Eintrag ist immutabel: Edit-Versuch wird abgelehnt, Wert bleibt', async ({ page }) => {
    test.setTimeout(240000);
    await page.goto(`/lightning/r/Recall_Resolution__c/${fx.rrsId}/view`, { waitUntil: 'domcontentloaded' });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    const details = page.getByRole('tab', { name: 'Details' });
    if (await details.isVisible().catch(() => false)) { await details.click(); await page.waitForTimeout(2000); }
    await expect(page.getByText(/TEST-564 E2E Resolution/i).first(),
      'Resolution-Eintrag (Notes) muss auf der Record-Page sichtbar sein').toBeVisible({ timeout: 30000 });

    // Felix-Edit fuer Notes (Probe: "Edit Notes"; kein Record-Level-Edit-Button).
    const edit = page.getByRole('button', { name: 'Edit Notes' });
    await expect(edit, 'Feld-Edit-Button fuer Notes muss vorhanden sein').toBeVisible({ timeout: 30000 });
    await edit.click();
    // LongTextArea rendert als textarea OHNE name-Attribut (gemessen): Locator + Inhalts-Check.
    const notesInput = page.locator('textarea').first();
    await expect(notesInput, 'Notes-Textarea muss im Edit-Modus erreichbar sein').toBeVisible({ timeout: 30000 });
    expect(await notesInput.inputValue(), 'Richtiges Feld erwischt: Textarea traegt den Original-NOTES').toContain('TEST-564 E2E Resolution');
    await notesInput.fill('TEST-564 MUTATED — dieser Wert darf NICHT persistieren');
    const save = page.getByRole('button', { name: 'Save', exact: true }).first();
    await expect(save, 'Save-Button muss erscheinen').toBeVisible({ timeout: 15000 });
    await save.click();
    await page.waitForTimeout(4000);

    const after = soql(`SELECT Notes__c FROM Recall_Resolution__c WHERE Id = '${fx.rrsId}'`);
    expect(after[0].Notes__c, 'Immutabilität: Edit-Versuch darf den Wert NICHT ändern').toBe(fx.rrsNotes);

    await page.goto(`/lightning/r/Recall_Resolution__c/${fx.rrsId}/view`, { waitUntil: 'domcontentloaded' });
    await page.waitForTimeout(3000);
    if (await details.isVisible().catch(() => false)) { await details.click(); await page.waitForTimeout(2000); }
    await expect(page.getByText(/TEST-564 E2E Resolution/i).first(),
      'Nach Edit-Versuch bleibt der Original-Eintrag sichtbar').toBeVisible({ timeout: 30000 });
  });
});
