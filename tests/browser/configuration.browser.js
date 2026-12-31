import { expect, it, vi } from "vitest";
import { page } from "vitest/browser";
import markup from "../../public/index.html?raw";
import "../../public/style.css";

it("opens and closes the configuration panel", async () => {
  const fixture = document.createElement("div");
  const html = new DOMParser().parseFromString(markup, "text/html");
  html.body.querySelectorAll("script").forEach(script => script.remove());
  fixture.append(...html.body.children);
  document.body.append(fixture);

  vi.stubGlobal("fetch", async (url) => {
    if (url === "/api/config") return Response.json({ requiresApiKey: false });
    if (url === "/api/models") return Response.json([]);
    throw new Error(`Unexpected request: ${url}`);
  });
  try {
    await import("../../public/app.js");
    const toggle = page.getByRole("button", { name: /Configuration/ });
    const panel = fixture.querySelector("#configBody");
    await expect.element(panel).not.toBeVisible();
    await toggle.click();
    await expect.element(panel).toBeVisible();
    await expect.element(toggle).toHaveAttribute("aria-expanded", "true");
    await toggle.click();
    await expect.element(panel).not.toBeVisible();
    await expect.element(toggle).toHaveAttribute("aria-expanded", "false");
  } finally {
    vi.unstubAllGlobals();
    fixture.remove();
  }
});
