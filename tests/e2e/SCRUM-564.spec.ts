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

  test('[AC13] Recall-Übersicht: Zähler == Live-SOQL, Overdue-Liste zeigt den überfälligen Kunden', async ({ page }) => {
    test.setTimeout(240000);
    const rec = soql(`SELECT Id, Name, Affected_Customer_Count__c, Affected_Device_Count__c, Informed_Customer_Count__c, Finished_Customer_Count__c FROM Recall__c WHERE Id = 'a0wWU000000C601YAC'`);
    expect(rec.length, 'Recall-Fixture fehlt').toBe(1);
    const r = rec[0];
    // Manuelle Zaehlung nach Rollup-Semantik (field-meta: Informed = Status != Not_Informed,
    // Finished = Status == Finished) — UI muss BEIDES matchen (Rollup-Feld und Fachwaehrheit).
    const rcus = soql(`SELECT Status__c FROM Recall_Customer__c WHERE Recall__c = '${r.Id}'`);
    const adps = soql(`SELECT Id FROM Affected_Device__c WHERE Recall__c = '${r.Id}'`);
    const manual = {
      customers: rcus.length,
      devices: adps.length,
      informed: rcus.filter((x) => x.Status__c !== 'Not_Informed').length,
      finished: rcus.filter((x) => x.Status__c === 'Finished').length,
    };
    // Overdue-Erwartung live aus SOQL (Semantik: Status Not_Informed + Frist in der Vergangenheit).
    const overdue = soql(`SELECT Account__r.Name FROM Recall_Customer__c WHERE Recall__c = '${r.Id}' AND Status__c = 'Not_Informed' AND Deadline_At__c != null AND Deadline_At__c < ${isoNow()}`);
    expect(overdue.length >= 1, 'Fixture muss mindestens einen ueberfaelligeren Kunden haben (AC13 ist sonst ungetestet)').toBeTruthy();

    await page.goto(`/lightning/r/Recall__c/${r.Id}/view`, { waitUntil: 'domcontentloaded' });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    // Verifiziert per ariaSnapshot-Probe 25.12.: Heading "Rueckruf-Uebersicht" [level=2],
    // vier Kacheln mit span.slds-text-heading_large + Label-Paragraph.
    await expect(page.getByRole('heading', { name: 'Rückruf-Übersicht' }),
      'Übersichtspanel muss auf der Recall-Seite gerendert sein (Platzierung Recall_RecordPage)').toBeVisible({ timeout: 60000 });

    const tile = (label: string) => page.locator('div.slds-tile').filter({ hasText: label }).locator('span.slds-text-heading_large').first();
    const expectTile = async (label: string, expected: number, soqlValue: number) => {
      await expect(tile(label), `Kachel-Label "${label}" muss existieren`).toBeVisible({ timeout: 30000 });
      const shown = Number((await tile(label).innerText()).trim());
      expect(shown, `Zähler "${label}": UI muss dem Rollup-Feld (${soqlValue}) entsprechen`).toBe(soqlValue);
      expect(shown, `Zähler "${label}": Rollup muss der manuellen Fachzaehlung (${expected}) entsprechen`).toBe(expected);
    };
    await expectTile('Kunden betroffen', manual.customers, Number(r.Affected_Customer_Count__c));
    await expectTile('Geräte betroffen', manual.devices, Number(r.Affected_Device_Count__c));
    await expectTile('Kunden informiert', manual.informed, Number(r.Informed_Customer_Count__c));
    await expectTile('Kunden abgeschlossen', manual.finished, Number(r.Finished_Customer_Count__c));

    // Overdue-Liste: Ueberschrift + genau die SOQL-Zeilen (Kunde, Frist, Verantwortlich).
    await expect(page.getByRole('heading', { name: /Überfällig/ }),
      'Overdue-Abschnitt mussueberschrift haben').toBeVisible({ timeout: 30000 });
    for (const row of overdue) {
      // Relationship-Feld kommt als verschachteltes Objekt ({'Account__r': {'Name': ...}}).
      const accName = row['Account__r'] ? row['Account__r']['Name'] : row['Account__r.Name'];
      await expect(page.getByRole('cell', { name: accName }),
        `Overdue-Zeile fuer ${accName} muss in der Liste stehen (SOQL erwartet ${overdue.length} Zeile(n))`).toBeVisible({ timeout: 30000 });
    }
    const dataRows = await page.locator('table tbody tr').count();
    expect(dataRows, 'Overdue-Tabelle: UI-Zeilen == SOQL-Zeilen').toBe(overdue.length);
  });

  test('[AC12] Case-Panel: offener Recall sichtbar + Kontakt erfassen setzt Kunde auf Informed', async ({ page }) => {
    test.setTimeout(300000);
    // Frisch gestempelte Fixture dieses Seeds (LIKE + neuesterCreatedDate, Haus 561).
    const caseB = soql(`SELECT Id, CaseNumber, AccountId FROM Case WHERE Subject LIKE 'TEST-564 E2E Fall B %' ORDER BY CreatedDate DESC LIMIT 1`);
    expect(caseB.length, 'Case-Fixture B fehlt nach Seed').toBe(1);
    const rcuB = soql(`SELECT Id, Status__c, Recall__c FROM Recall_Customer__c WHERE Account__c = '${caseB[0].AccountId}'`);
    expect(rcuB.length, 'RCU-Fixture B fehlt nach Seed').toBe(1);
    const recall = soql(`SELECT Name FROM Recall__c WHERE Id = '${rcuB[0].Recall__c}'`);
    const recallName = recall[0].Name;

    // Vorbedingung: Fixture-RCU ist frisch (Not_Informed) — der Test wechselt sie auf Informed.
    // RCT-Eintraege sind immutabel (AC14) und koennen NICHT geloescht werden: jeder Lauf legt
    // einen Kontakt-Zusatz an (dokumentierter Leak, Haus-Sweep nicht moeglich) — daher Delta-
    // Assertion statt Absolutzaehlung.
    // COUNT(Id) — NICHT COUNT():COUNT() legt die Zahl in totalSize, records bleibt LEER (Haus-Befund).
    const contactsBefore = soql(`SELECT COUNT(Id) FROM Recall_Contact__c WHERE Recall_Customer__c = '${rcuB[0].Id}'`);
    const before = soql(`SELECT Status__c FROM Recall_Customer__c WHERE Id = '${rcuB[0].Id}'`);
    expect(before[0].Status__c, 'Fixture-RCU B muss vor dem Test Not_Informed sein').toBe('Not_Informed');

    await page.goto(`/lightning/r/Case/${caseB[0].Id}/view`, { waitUntil: 'domcontentloaded' });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    // Verifiziert per ariaSnapshot-Probe 25.12.: Heading "Offene Rueckrufe (Kunde)",
    // strong RCL-Name, Badge "Gefahr fuer Personen", "Kunde-Status: Not_Informed",
    // Button "Kontakt erfassen"; Formular: Kanal-Combobox, Checkbox "Echtperson bestaetigt ...",
    // Textarea "Aeusserung des Kunden", Buttons Speichern/Abbrechen.
    await expect(page.getByRole('heading', { name: 'Offene Rückrufe (Kunde)' }),
      'Recall-Panel muss auf der Case-Seite gerendert sein (Platzierung Case_Recall_RecordPage)').toBeVisible({ timeout: 60000 });
    await expect(page.getByText(recallName).first(), `Der offene Recall ${recallName} muss im Panel stehen`).toBeVisible({ timeout: 30000 });
    await expect(page.getByText('Gefahr für Personen').first(), 'Gefahr-Badge muss zeigen (Severity Gefahr_fuer_Personen)').toBeVisible({ timeout: 30000 });
    await expect(page.getByText('Kunde-Status: Not_Informed').first(), 'Kundenstatus muss im Panel stehen').toBeVisible({ timeout: 30000 });

    await page.getByRole('button', { name: 'Kontakt erfassen' }).click();
    // Checkbox: das styled span.slds-checkbox INTERCEPTS Pointer-Events auf dem input
    // (gemessen) — Klick auf das Labeltext-Element toggelt nativ, danach State pruefen.
    const confirmedLabel = page.getByText(/Echtperson bestätigt/).first();
    await expect(confirmedLabel, 'Bestaetigungs-Checkbox muss im Formular erscheinen').toBeVisible({ timeout: 30000 });
    await confirmedLabel.click();
    await expect(page.getByLabel(/Echtperson bestätigt/), 'Checkbox muss nach Label-Klick gecheckt sein').toBeChecked();
    const stamp = new Date().toISOString();
    const statement = `TEST-564 E2E Kontakt aus dem Case ${stamp}`;
    const stmt = page.getByLabel(/Äußerung des Kunden/);
    await expect(stmt, 'Statement-Textarea muss im Formular erscheinen').toBeVisible({ timeout: 30000 });
    await stmt.fill(statement);
    await page.getByRole('button', { name: 'Speichern' }).click();

    // Falsifizierbarer Kern: der Kontakt wurde erfasst und der Kunde zaehlt als informiert.
    await page.waitForTimeout(5000);
    const after = soql(`SELECT Status__c, Informed_At__c, Informed_By__c FROM Recall_Customer__c WHERE Id = '${rcuB[0].Id}'`);
    expect(after[0].Status__c, 'AC12/AC6: bestätigter Kontakt aus dem Case muss den Kunden auf Informed setzen').toBe('Informed');
    expect(after[0].Informed_At__c, 'Informed-Zeitpunkt muss gesetzt sein').not.toBeNull();
    expect(after[0].Informed_By__c, 'Informed-Verantwortlicher muss gesetzt sein').not.toBeNull();
    const contactsAfter = soql(`SELECT COUNT(Id) FROM Recall_Contact__c WHERE Recall_Customer__c = '${rcuB[0].Id}'`);
    expect(Number(contactsAfter[0].expr0), 'Genau EIN neuer Kontakt-Eintrag (Delta, RCT ist immutabel)').toBe(Number(contactsBefore[0].expr0) + 1);
    const newest = soql(`SELECT Statement__c FROM Recall_Contact__c WHERE Recall_Customer__c = '${rcuB[0].Id}' ORDER BY CreatedDate DESC LIMIT 1`);
    expect(newest[0].Statement__c, 'Der erfasste Kontakt traegt das eingegebene Statement').toBe(statement);
  });
});

function isoNow(): string {
  // SOQL-Datetime-Kriterium: OHNE Huehrzeichen (gemessen: "must be of type dateTime
  // and should not be enclosed in quotes") — 2026-12-25T12:00:00Z.
  return new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
}
