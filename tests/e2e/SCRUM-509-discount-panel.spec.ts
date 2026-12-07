import { test, expect } from "@playwright/test";
import { openRecordPage } from "./record-page";

/**
 * [SCRUM-509] E2E AC7 (Approver-View) + AC10 (Status-Sichtbarkeit) +
 * AC5-Negativ (kein Decide-UI fuer Nicht-Approver).
 *
 * Fixture: DRQ-0003 (a0RWU00000Aocyn2AB) — benannte Architect-Fixture,
 * Owner = CLI-User (sichtbar), Opportunity 'RB-6 share probe', 20 %,
 * Pending (Manager), Approver Meerwais Osmani, Historie 1x Submitted|devops-agent,
 * canDecide=false (Requester ist nicht der Approver).
 * Alle Werte sind gemessen (Aura-Intercept 2026-12-07, SCRUM-512-Belegkette).
 *
 * STATUS: Der AC7-Werte-Test ist durch SCRUM-512 blockiert (Test-Org liefert
 * ein stale compiliertes Bundle — Payload kommt voll an, DOM bleibt leer).
 * Er wird gruen, sobald 512 gefixt ist (Bundle-Redeploy). Die Label-Asserts
 * (Aktivierungs-Nachweis) und die Listen-View-Asserts sind unabhaengig davon.
 *
 * Keine Org-Daten werden angelegt -> kein Cleanup noetig (Haus-Regel 497).
 * List-View-Spalten gemessen (My_Discount_Requests.listView-meta.xml):
 * Opportunity__c, Requested_Discount_Pct__c, Status__c, Current_Level__c,
 * Current_Approver__c, Reminded__c — KEINE Name-Spalte, filterScope=Mine.
 */

const REQ_ID = "a0RWU00000Aocyn2AB"; // DRQ-0003

test("[SCRUM-509 AC7] Approver-View: Chance, Rabatt, Status, Approver, Historie", async ({
  page
}) => {
  await openRecordPage(page, `/lightning/r/Discount_Request__c/${REQ_ID}/view`);
  // Werte kommen asynchron (imperativer Apex-Load) — erst auf das letzte
  // Panel-Label warten, Expect-Retries decken die Restlatenz ab.
  await page
    .getByText("Approval history")
    .first()
    .waitFor({ state: "visible", timeout: 30000 });

  // Sektions-Labels = Aktivierungs-Nachweis (actionOverrides, Runde 2 gruen):
  for (const label of [
    "Opportunity",
    "Requested discount",
    "Reason (rep)",
    "Deal without the discount",
    "Current approver"
  ]) {
    await expect(page.getByText(label).first()).toBeVisible();
  }

  // Werte aus dem gemessenen Payload (BLOCKIERT durch SCRUM-512 bis Fix):
  await expect(page.getByText("RB-6 share probe").first()).toBeVisible();
  await expect(page.getByText("20 %").first()).toBeVisible();
  await expect(page.getByText("Pending (level Manager)").first()).toBeVisible();
  await expect(page.getByText("Meerwais Osmani").first()).toBeVisible();
  // Historien-Zeile (entries: Submitted | devops-agent | Manager):
  await expect(page.getByText("Submitted").first()).toBeVisible();
  await expect(page.getByText("devops-agent").first()).toBeVisible();
  // Hinweis: 'Reason (rep)'-Wert ist in der Fixture leer (Reason__c=null) —
  // nur das Label assertbar; die Reason-Semantik ist Apex-belegt (ac7*).
});

test("[SCRUM-509 AC5] Nicht-Approver sieht keine Decide-Buttons", async ({
  page
}) => {
  await openRecordPage(page, `/lightning/r/Discount_Request__c/${REQ_ID}/view`);
  await page
    .getByText("Approval history")
    .first()
    .waitFor({ state: "visible", timeout: 30000 });

  // CLI-User ist Requester, nicht Approver (Payload: canDecide=false)
  // -> Approve/Reject duerfen NICHT rendern. (Solange 512 offen ist, besteht
  // das auch bei leerem Rendering — nach dem Fix gilt es fuer den richtigen
  // Grund: canDecide=false.)
  await expect(page.getByRole("button", { name: "Approve" })).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Reject" })).toHaveCount(0);
});

test("[SCRUM-509 AC10] Rep sieht Status aller eigenen Antraege (List View)", async ({
  page
}) => {
  await page.goto(
    "/lightning/o/Discount_Request__c/list?filterName=My_Discount_Requests",
    { waitUntil: "domcontentloaded", timeout: 60000 }
  );
  await page
    .locator("div.slds-global-header, one-appnav")
    .first()
    .waitFor({ state: "visible", timeout: 60000 });

  // filterScope=Mine, Owner=CLI-User -> Zeilen DRQ-0000..0003; Spalten
  // umfassen Status__c und Opportunity__c. DRQ-0003: Pending + RB-6 share probe.
  await expect(page.getByText("Pending").first()).toBeVisible();
  await expect(page.getByText("RB-6 share probe").first()).toBeVisible();
});
