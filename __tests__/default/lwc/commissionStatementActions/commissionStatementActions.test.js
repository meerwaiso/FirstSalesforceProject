import { createElement } from "lwc";
import CommissionStatementActions from "c/commissionStatementActions";

// Apex-Importe als virtual modules mocken (sfdx-lwc-jest kennt Apex nicht).
const mockGetStatement = jest.fn();
const mockApproveStatement = jest.fn();
const mockRegenerateStatement = jest.fn();
jest.mock(
  "@salesforce/apex/CommissionApprovalController.getStatement",
  // lazy delegate: the factory must not capture the mock variable
  // at module-evaluation time, otherwise the component gets an
  // unconfigured stub and every call answers undefined.
  () => ({ default: (...args) => mockGetStatement(...args) }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/CommissionApprovalController.approve",
  // lazy delegate: the factory must not capture the mock variable
  // at module-evaluation time, otherwise the component gets an
  // unconfigured stub and every call answers undefined.
  () => ({ default: (...args) => mockApproveStatement(...args) }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/CommissionApprovalController.regenerate",
  // lazy delegate: the factory must not capture the mock variable
  // at module-evaluation time, otherwise the component gets an
  // unconfigured stub and every call answers undefined.
  () => ({ default: (...args) => mockRegenerateStatement(...args) }),
  { virtual: true }
);

const DRAFT = {
  status: "OK",
  id: "a0T5070000000001",
  name: "Abrechnung 2026-01",
  repId: "005507000000001",
  periodMonth: "2026-01-01",
  statusCode: "Draft",
  approved: false,
  total: 3400,
  teamName: "Nord",
  approvedByName: null,
  isDraft: true,
  canApprove: true,
  canRegenerate: true
};

function makeComponent(props) {
  const element = createElement("c-commission-statement-actions", {
    is: CommissionStatementActions
  });
  Object.assign(element, props);
  document.body.appendChild(element);
  return element;
}

// Ein Promise-Resolve genuegt in sfdx-lwc-jest nicht fuer ein Re-Render:
// die Reaktivitaet braucht mehrere Microtasks plus einen Macrotask.
async function flush(times) {
  for (let i = 0; i < (times || 1); i += 1) {
    await Promise.resolve();
    await Promise.resolve();
    await new Promise((resolve) => {
      setTimeout(resolve, 0);
    });
  }
}

describe("c-commission-statement-actions", () => {
  afterEach(() => {
    document.body.innerHTML = "";
    mockGetStatement.mockReset();
    mockApproveStatement.mockReset();
    mockRegenerateStatement.mockReset();
  });

  it("zeigt den Loading-Zustand, bevor Apex geantwortet hat", () => {
    mockGetStatement.mockReturnValue(new Promise(() => {}));
    const element = makeComponent({ recordId: "a0T5070000000001" });
    expect(
      element.shadowRoot.querySelector("lightning-spinner")
    ).not.toBeNull();
  });

  it("rendert Status, Team und Gesamt aus der Antwort", async () => {
    mockGetStatement.mockResolvedValue(DRAFT);
    const element = makeComponent({ recordId: "a0T5070000000001" });
    await flush(3);

    const text = element.shadowRoot.textContent;
    expect(text).toContain("Nord");
    expect(text).toContain("3.400,00");
    // der Status steht an der label-EIGENSCHAFT des Badges — LWC setzt sie
    // als Property, nicht als Attribut, deshalb nicht ueber getAttribute
    const badge = element.shadowRoot.querySelector("lightning-badge");
    expect(badge).not.toBeNull();
    expect(badge.label).toBe("Entwurf");
  });

  it("blendet beide Aktions-Buttons ein, wenn die Erlaubnis gesetzt ist", async () => {
    mockGetStatement.mockResolvedValue(DRAFT);
    const element = makeComponent({ recordId: "a0T5070000000001" });
    await flush(3);

    const labels = Array.from(
      element.shadowRoot.querySelectorAll("lightning-button")
    ).map((b) => b.label);
    expect(labels).toContain("Freigeben");
    expect(labels).toContain("Neu berechnen");
  });

  it("blendet die Buttons aus, wenn der Nutzer keine Erlaubnis hat", async () => {
    mockGetStatement.mockResolvedValue({
      ...DRAFT,
      canApprove: false,
      canRegenerate: false
    });
    const element = makeComponent({ recordId: "a0T5070000000001" });
    await flush(3);

    const labels = Array.from(
      element.shadowRoot.querySelectorAll("lightning-button")
    ).map((b) => b.label);
    expect(labels).not.toContain("Freigeben");
    expect(labels).not.toContain("Neu berechnen");
  });

  it("ruft approve mit der Record-ID auf und laedt danach neu", async () => {
    mockGetStatement.mockResolvedValue(DRAFT);
    mockApproveStatement.mockResolvedValue({
      status: "OK",
      message: "Freigegeben."
    });
    const element = makeComponent({ recordId: "a0T5070000000001" });
    await flush(3);

    const approveButton = Array.from(
      element.shadowRoot.querySelectorAll("lightning-button")
    ).find((b) => b.label === "Freigeben");
    approveButton.click();
    await flush(6);

    expect(mockApproveStatement).toHaveBeenCalledWith({
      statementId: "a0T5070000000001"
    });
    // einmal fuer den ersten Load, einmal nach der Aktion
    expect(mockGetStatement).toHaveBeenCalledTimes(2);
  });

  it("zeigt eine abgelehnte Freigabe als Meldung, nicht als Absturz", async () => {
    mockGetStatement.mockResolvedValue(DRAFT);
    mockApproveStatement.mockRejectedValue({
      body: { message: "Abgeschlossen — gesperrt" }
    });
    const element = makeComponent({ recordId: "a0T5070000000001" });
    await flush(3);

    const approveButton = Array.from(
      element.shadowRoot.querySelectorAll("lightning-button")
    ).find((b) => b.label === "Freigeben");
    approveButton.click();
    await flush(6);

    expect(element.shadowRoot.textContent).toContain("gesperrt");
    expect(element.shadowRoot.querySelector(".s-error")).not.toBeNull();
  });

  it("zeigt QUEUED als Erfolgsmeldung und laedt neu (AC8/F1: async batch)", async () => {
    mockGetStatement.mockResolvedValue(DRAFT);
    mockRegenerateStatement.mockResolvedValue({
      status: "QUEUED",
      message: "Neuberechnung gestartet"
    });
    const element = makeComponent({ recordId: "a0T5070000000001" });
    await flush(3);

    const recalcButton = Array.from(
      element.shadowRoot.querySelectorAll("lightning-button")
    ).find((b) => b.label === "Neu berechnen");
    recalcButton.click();
    await flush(6);

    expect(element.shadowRoot.textContent).toContain("Neuberechnung gestartet");
    expect(element.shadowRoot.querySelector(".s-error")).toBeNull();
    // einmal fuer den ersten Load, einmal nach der Aktion
    expect(mockGetStatement).toHaveBeenCalledTimes(2);
  });

  it("zeigt den NO_ACCESS-Zustand statt Daten", async () => {
    mockGetStatement.mockResolvedValue({ status: "NO_ACCESS", rows: [] });
    const element = makeComponent({ recordId: "a0T5070000000001" });
    await flush(3);

    expect(element.shadowRoot.textContent).toContain("Keine Berechtigung");
    expect(element.shadowRoot.querySelector("lightning-badge")).toBeNull();
  });

  it("meldiert einen Fehler mit Wiederholungsmoeglichkeit", async () => {
    mockGetStatement.mockRejectedValue({ body: { message: "Boom" } });
    const element = makeComponent({ recordId: "a0T5070000000001" });
    await flush(3);

    expect(element.shadowRoot.textContent).toContain("Boom");
    const retry = Array.from(
      element.shadowRoot.querySelectorAll("lightning-button")
    ).find((b) => b.label === "Erneut versuchen");
    expect(retry).toBeDefined();
  });

  it("verlangt eine Record-ID", async () => {
    const element = makeComponent({ recordId: undefined });
    await flush(3);
    expect(mockGetStatement).not.toHaveBeenCalled();
    expect(element.shadowRoot.textContent).toContain("Keine Abrechnungs-ID");
  });
});
