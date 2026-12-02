// @vitest-environment happy-dom
import { beforeEach, expect, test } from "vitest";
import { mark, overlay } from "./overlay";
import { treeText } from "./tree";

let hosts = "html > :not(head, body)";

beforeEach(() => {
  document.querySelectorAll(hosts).forEach((host) => host.remove());
  document.body.innerHTML = "<p>Hello</p>";
});

test("draws one hidden-from-readers host and toggles it", async () => {
  await overlay(true);
  await overlay(true);
  let found = document.querySelectorAll(hosts);
  expect(found).toHaveLength(1);
  let host = found[0] as HTMLElement;
  expect(host.localName).toMatch(/^[a-z]{4}-[a-z]{6}$/);
  expect(host.getAttribute("aria-hidden")).toBe("true");
  expect(host.shadowRoot).toBeNull();
  expect(host.style.getPropertyValue("display")).toBe("block");
  await overlay(false);
  expect(host.style.getPropertyValue("display")).toBe("none");
});

test("marks nothing on a page without the overlay", () => {
  mark({ kind: "click", point: { left: 10, top: 10 } });
  expect(document.querySelector(hosts)).toBeNull();
});

test("marks stay out of the page and read_page", async () => {
  await overlay(true);
  let before = document.documentElement.outerHTML;
  mark({ kind: "click", point: { left: 10, top: 10 } });
  mark({ kind: "type", rect: { left: 0, top: 0, width: 50, height: 20 } });
  mark({ kind: "drag", from: { left: 0, top: 0 }, to: { left: 40, top: 30 } });
  expect(document.documentElement.outerHTML).toBe(before);
  expect(treeText(document.documentElement, "all", 10000).text).not.toMatch(
    /overlay/,
  );
});
