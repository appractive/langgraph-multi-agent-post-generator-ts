import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { page, userEvent } from "vitest/browser";
import markup from "../../public/index.html?raw";
import appScript from "../../public/app.js?raw";
import "../../public/style.css";

const TABS = [
  {
    id: "tab-researchPane",
    paneId: "researchPane",
    title: "🔬 Researcher Agent",
  },
  {
    id: "tab-outlinePane",
    paneId: "outlinePane",
    title: "📋 Planner Agent",
  },
  {
    id: "tab-draftPane",
    paneId: "draftPane",
    title: "✍️ Writer Agent",
  },
  {
    id: "tab-reviewPane",
    paneId: "reviewPane",
    title: "🔍 Reviewer Agent",
  },
  {
    id: "tab-finalPane",
    paneId: "finalPane",
    title: "✨ Final Published Article",
  },
];

let fixture;

function assertActiveTabState(root, activeIndex) {
  const buttons = Array.from(root.querySelectorAll("#resultArea > .tabs-header > .tab-btn"));
  const panes = Array.from(root.querySelectorAll("#resultArea .tab-content > .tab-pane"));
  const expected = TABS[activeIndex];

  expect(buttons).toHaveLength(TABS.length);
  expect(panes).toHaveLength(TABS.length);

  buttons.forEach((btn, idx) => {
    const isActive = idx === activeIndex;
    expect(btn.classList.contains("active")).toBe(isActive);
    expect(btn.getAttribute("aria-selected")).toBe(isActive ? "true" : "false");
    expect(btn.getAttribute("tabindex")).toBe(isActive ? "0" : "-1");
  });

  panes.forEach((pane) => {
    const isExpected = pane.id === expected.paneId;
    expect(pane.getAttribute("role")).toBe("tabpanel");
    expect(pane.classList.contains("hidden")).toBe(!isExpected);
  });

  const activeButton = buttons[activeIndex];
  expect(activeButton.getAttribute("aria-controls")).toBe(expected.paneId);
  expect(activeButton.getAttribute("data-target")).toBe(expected.paneId);

  const explainerTitle = root.querySelector("#explainerTitle");
  expect(explainerTitle?.textContent?.trim()).toBe(expected.title);
}

describe("horizontal implementation tabs", () => {
  beforeEach(async () => {
    await page.viewport(1280, 800);

    fixture = document.createElement("div");
    const html = new DOMParser().parseFromString(markup, "text/html");
    html.body.querySelectorAll("script").forEach((script) => script.remove());
    fixture.append(...html.body.children);
    document.body.append(fixture);

    vi.stubGlobal("fetch", async (url) => {
      if (url === "/api/config") return Response.json({ requiresApiKey: false });
      if (url === "/api/models") return Response.json([]);
      throw new Error(`Unexpected request: ${url}`);
    });

    // Execute app.js in a fresh function scope per test so top-level DOM queries
    // bind to the newly mounted fixture instead of a cached ESM evaluation.
    new Function(appScript)();
  });

  afterEach(async () => {
    vi.unstubAllGlobals();
    fixture?.remove();
    fixture = undefined;
    await page.viewport(1280, 800);
  });

  it("renders tabs horizontally above the workspace on desktop (1280x800)", async () => {
    await page.viewport(1280, 800);

    const tabsHeader = fixture.querySelector("#resultArea > .tabs-header");
    const tabButtons = Array.from(fixture.querySelectorAll("#resultArea > .tabs-header > .tab-btn"));
    const explainer = fixture.querySelector("#pipelineExplainer");
    const tabContent = fixture.querySelector("#resultArea .tab-content");

    expect(tabButtons).toHaveLength(5);

    const rects = tabButtons.map((btn) => btn.getBoundingClientRect());
    for (let i = 1; i < rects.length; i += 1) {
      expect(Math.abs(rects[i].top - rects[0].top)).toBeLessThanOrEqual(2);
      expect(rects[i].left).toBeGreaterThan(rects[i - 1].left);
    }

    const tabsHeaderRect = tabsHeader.getBoundingClientRect();
    const explainerRect = explainer.getBoundingClientRect();
    const tabContentRect = tabContent.getBoundingClientRect();

    expect(tabsHeaderRect.bottom).toBeLessThanOrEqual(explainerRect.top + 1);
    expect(tabsHeaderRect.bottom).toBeLessThanOrEqual(tabContentRect.top + 1);
  });

  it("keeps tabs in a single horizontal row on mobile (390x844) without page-level overflow", async () => {
    await page.viewport(390, 844);

    const tabButtons = Array.from(fixture.querySelectorAll("#resultArea > .tabs-header > .tab-btn"));
    expect(tabButtons).toHaveLength(5);

    const rects = tabButtons.map((btn) => btn.getBoundingClientRect());
    for (let i = 1; i < rects.length; i += 1) {
      expect(Math.abs(rects[i].top - rects[0].top)).toBeLessThanOrEqual(2);
      expect(rects[i].left).toBeGreaterThan(rects[i - 1].left);
    }

    expect(document.documentElement.scrollWidth).toBeLessThanOrEqual(window.innerWidth + 1);
  });

  it("switches tabs on click and synchronizes ARIA state, panels, and explainer title", async () => {
    const tabsHeader = fixture.querySelector("#resultArea > .tabs-header");
    expect(tabsHeader?.getAttribute("role")).toBe("tablist");
    expect(tabsHeader?.getAttribute("aria-orientation")).toBe("horizontal");

    assertActiveTabState(fixture, 0);

    for (const targetIndex of [1, 2, 3, 4]) {
      const targetBtn = fixture.querySelector(`#${TABS[targetIndex].id}`);
      await userEvent.click(targetBtn);
      assertActiveTabState(fixture, targetIndex);
    }
  });

  it("supports horizontal keyboard navigation with ArrowRight, ArrowLeft, Home, and End", async () => {
    const researchTab = fixture.querySelector("#tab-researchPane");
    researchTab.focus();
    expect(document.activeElement).toBe(researchTab);
    assertActiveTabState(fixture, 0);

    await userEvent.keyboard("{ArrowRight}");
    expect(document.activeElement).toBe(fixture.querySelector("#tab-outlinePane"));
    assertActiveTabState(fixture, 1);

    await userEvent.keyboard("{End}");
    expect(document.activeElement).toBe(fixture.querySelector("#tab-finalPane"));
    assertActiveTabState(fixture, 4);

    await userEvent.keyboard("{ArrowRight}");
    expect(document.activeElement).toBe(fixture.querySelector("#tab-researchPane"));
    assertActiveTabState(fixture, 0);

    await userEvent.keyboard("{ArrowLeft}");
    expect(document.activeElement).toBe(fixture.querySelector("#tab-finalPane"));
    assertActiveTabState(fixture, 4);

    await userEvent.keyboard("{Home}");
    expect(document.activeElement).toBe(fixture.querySelector("#tab-researchPane"));
    assertActiveTabState(fixture, 0);
  });
});
