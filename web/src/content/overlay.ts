import logo from "../../../docs/logo/logo-small-color.svg";
import type {
  Mark,
  OverlayResult,
  PilotedQuery,
  Point,
} from "../shared/protocol";

// A pilot tab's top frame shows an edge glow in the person's accent color and a logo badge, and briefly marks where each action lands. It all sits in a closed
// shadow root under an aria-hidden host, so page walks, Accessibility and hit tests never see it, and marking adds nothing the diff's MutationObserver sees.
// Styles go through CSSOM and a constructed sheet, since a page CSP without 'unsafe-inline' blocks a <style> element and a style attribute even from a content script.
let host: HTMLElement | null = null;
let root: ShadowRoot | null = null;
let markMs = 1400;
let fadeMs = 250;

let style = `
.glow { position: fixed; inset: 0; box-shadow: inset 0 0 88px 26px color-mix(in srgb, -apple-system-control-accent 60%, transparent); animation: pulse 2.4s ease-in-out infinite alternate; }
.badge { position: fixed; top: 12px; right: 12px; display: flex; padding: 6px 8px; border-radius: 999px; background: rgb(28 24 22 / 0.85); box-shadow: 0 4px 16px rgb(0 0 0 / 0.3); }
.badge svg { width: 32px; height: 20px; }
.ring, .box, .line { position: fixed; transition: opacity ${fadeMs}ms; }
.ring { width: 32px; height: 32px; margin: -16px 0 0 -16px; border-radius: 50%; border: 2px solid rgb(232 0 232); background: rgb(232 0 232 / 0.2); box-sizing: border-box; animation: ripple 0.7s ease-out infinite; }
.box { border-radius: 6px; background: rgb(232 0 232 / 0.08); box-shadow: 0 0 0 2px rgb(232 0 232), 0 0 14px 4px rgb(232 0 232 / 0.45); }
.line { height: 0; border-top: 2px dashed rgb(232 0 232); transform-origin: 0 0; }
@keyframes ripple { from { transform: scale(0.5); } to { transform: scale(1.3); background-color: rgb(232 0 232 / 0); } }
@keyframes pulse { from { opacity: 0.6; } to { opacity: 1; } }
@media (prefers-reduced-motion: reduce) { .glow, .ring { animation: none; } }
`;

function attach() {
  // A random custom element name per page load, so a page cannot find the host by a fixed tag.
  let letters = (count: number) =>
    Array.from(crypto.getRandomValues(new Uint8Array(count)), (byte) =>
      String.fromCharCode(97 + (byte % 26)),
    ).join("");
  host = document.createElement(`${letters(4)}-${letters(6)}`);
  host.setAttribute("aria-hidden", "true");
  host.style.cssText =
    "all: initial !important; display: block !important; position: fixed !important; inset: 0 !important; z-index: 2147483647 !important; pointer-events: none !important;";
  root = host.attachShadow({ mode: "closed" });
  let sheet = new CSSStyleSheet();
  sheet.replaceSync(style);
  root.adoptedStyleSheets = [sheet];
  root.innerHTML = `<div class="glow"></div><div class="badge">${logo}</div>`;
  document.documentElement.append(host);
}

// The app sends requests only to tabs a session owns, so any request shows the overlay: the piloted ask fails while the background wakes, and a page that replaces its root element drops the host.
export function keepOverlay() {
  if (window === window.top && document.documentElement && !host?.isConnected)
    attach();
}

// A capture sees only what the page has painted, so hiding waits for the frame that paints it; a hidden page paints nothing, so it does not wait.
let painted = () =>
  Promise.race([
    new Promise((resolve) =>
      requestAnimationFrame(() => requestAnimationFrame(resolve)),
    ),
    new Promise((resolve) => setTimeout(resolve, 100)),
  ]);

export async function overlay(shown: boolean): Promise<OverlayResult> {
  if (window !== window.top || !document.documentElement) return { ok: true };

  if (!host?.isConnected) attach();

  host!.style.setProperty("display", shown ? "block" : "none", "important");

  if (!shown && document.visibilityState === "visible") await painted();

  return { ok: true };
}

// The ripple is infinite, which the diff's animation finishing skips; a finished fade only hides a marker early.
function place(className: string, styles: Partial<CSSStyleDeclaration>) {
  let marker = document.createElement("div");
  marker.className = className;
  Object.assign(marker.style, styles);
  root!.append(marker);
  setTimeout(() => (marker.style.opacity = "0"), markMs);
  setTimeout(() => marker.remove(), markMs + fadeMs);
}

let ring = (point: Point) =>
  place("ring", { left: `${point.left}px`, top: `${point.top}px` });

// Marks only a tab the overlay already covers, so a page the pilot does not own never gets a host.
export function mark(request: Mark): OverlayResult {
  if (window !== window.top || !host?.isConnected) return { ok: true };

  if (request.kind === "click") ring(request.point);

  if (request.kind === "type")
    place("box", {
      left: `${request.rect.left}px`,
      top: `${request.rect.top}px`,
      width: `${request.rect.width}px`,
      height: `${request.rect.height}px`,
    });

  if (request.kind === "drag") {
    let { from, to } = request;
    place("line", {
      left: `${from.left}px`,
      top: `${from.top}px`,
      width: `${Math.hypot(to.left - from.left, to.top - from.top)}px`,
      transform: `rotate(${Math.atan2(to.top - from.top, to.left - from.left)}rad)`,
    });
    ring(from);
    ring(to);
  }

  return { ok: true };
}

// The background answers for pilot tabs only; any failure, such as a background still waking, leaves the page as it was.
export async function askPiloted() {
  if (window !== window.top) return;

  let query: PilotedQuery = { op: "piloted" };
  let piloted = await browser.runtime.sendMessage(query).catch(() => false);

  if (piloted !== true) return;

  if (document.documentElement) {
    void overlay(true);
    return;
  }

  document.addEventListener("DOMContentLoaded", () => void overlay(true), {
    once: true,
  });
}
