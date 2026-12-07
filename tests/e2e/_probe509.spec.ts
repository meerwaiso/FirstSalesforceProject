import { test } from "@playwright/test";
import { openRecordPage } from "./record-page";

/**
 * [PROBE-509] Misst, ob das Panel discountApprovalPanel auf der
 * Discount_Request-Record-Seite rendert — Voraussetzung fuer AC7/AC10-E2E
 * (Architect 24407: FlexiPage-Zuweisung = ORG-SCHRITT).
 *
 * Fixture: DRQ-0003 (a0RWU00000Aocyn2AB), Owner = CLI-User -> sichtbar.
 * Panel-Marker aus discountApprovalPanel.html (Repo-Stand b3eb692):
 *   "Opportunity", "Requested discount", "Reason (rep)",
 *   "Deal without the discount", "Status", "Current approver",
 *   "Approval history"
 */

const REQ_ID = "a0RWU00000Aocyn2AB"; // DRQ-0003, Pending, 20 %, Owner CLI-User

test("[PROBE-509] discountApprovalPanel auf Discount_Request-Record", async ({
  page
}) => {
  await openRecordPage(page, `/lightning/r/Discount_Request__c/${REQ_ID}/view`);
  // Panel-Werte kommen asynchron (imperativer Apex-Load) — auf das letzte
  // Panel-Label warten + Gnadenfrist, dann werten (Probe-Runde-2-Befund:
  // Labels rendernten sofort, Werte waren im 2.5s-Snapshot noch leer).
  await page
    .getByText("Approval history")
    .first()
    .waitFor({ state: "visible", timeout: 30000 });
  await page.waitForTimeout(5000);
  const body = await page.locator("body").innerText();
  const valueMarkers = [
    "DRQ-0003",
    "20,00",
    "Meerwais",
    "Pending",
    "not visible",
    "Fehler",
    "Error",
    "ENT-"
  ];
  console.log(
    "VALUE_MARKER:",
    valueMarkers.map((m) => `${m}=${body.includes(m)}`).join(" ")
  );
  const markers = [
    "Requested discount",
    "Approval history",
    "Current approver",
    "Reason (rep)",
    "Deal without the discount",
    "Status"
  ];
  console.log(
    "PANEL_MARKER:",
    markers.map((m) => `${m}=${body.includes(m)}`).join(" ")
  );
  console.log("URL:", page.url());
  console.log("BODY_DUMP:", body.replace(/\s+/g, " ").slice(0, 6500));
});
