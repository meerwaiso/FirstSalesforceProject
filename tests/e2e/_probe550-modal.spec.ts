import { test } from '@playwright/test';

/**
 * [PROBE] SCRUM-550 — Struktur des Zeitbuchung New-MODALS (nicht geraten).
 * Wegwerf-Sonde: dokumentiert Feld-Namen, Labels, Buttons des New-Formulars,
 * damit die Spec verifizierte LookerUses statt Guesses enthaelt.
 */

test('[PROBE-550] Zeitbuchung New-Modal dumpen', async ({ page }) => {
  test.setTimeout(180000);
  await page.goto('/lightning/o/Zeitbuchung__c/list', { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.waitForTimeout(6000); // Controls malen ~6 s nach dem Header (Haus)

  const neu = page.getByRole('button', { name: 'New' }).first();
  await neu.waitFor({ state: 'visible', timeout: 20000 });
  await neu.click();
  await page.waitForTimeout(5000);

  const dialog = page.locator('[role="dialog"], div.forceModalDialog, lightning-modal-dialog').last();
  await dialog.waitFor({ state: 'visible', timeout: 20000 });

  const labels = await dialog.locator('label').all();
  for (const l of labels) {
    console.log('LABEL:', (await l.innerText()).trim(), '| for=', await l.getAttribute('for'));
  }
  const inputs = await dialog.locator('input, textarea').all();
  for (const i of inputs) {
    console.log('INPUT: name=', await i.getAttribute('name'),
      '| aria=', await i.getAttribute('aria-label'),
      '| type=', await i.getAttribute('type'),
      '| role=', await i.getAttribute('role'),
      '| visible=', await i.isVisible());
  }
  const btns = await dialog.locator('button').all();
  for (const b of btns) {
    const t = (await b.innerText().catch(() => '')).trim();
    console.log('BTN:', t || '(icon)', '| name=', await b.getAttribute('name'), '| aria=', await b.getAttribute('aria-label'));
  }
});