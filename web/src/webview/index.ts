// The content script for a WKWebView host, which injects this bundle into a content world of its own and main.js into the page's world, then calls
// safaripilot(request) with callAsyncJavaScript. The shim is imported first, so the content script registers its listener with it.
import { page } from "./shim";
import "../content/index";
import { failureFrom } from "../background/frames";
import { replBody } from "../background/javascript";
import { deepElementFromPoint } from "../content/hit";
import { takeBody } from "../content/network";
import { refFor } from "../content/refs";
import type {
  BodyRecord,
  ContentRequest,
  ContentResponse,
  Failure,
} from "../shared/protocol";

// A load the page's resource timing lists: id is its place in that list, time epoch ms, status null when nothing reports it.
export type Resource = {
  id: number;
  url: string;
  kind: string;
  status: number | null;
  time: number;
  durationMs: number;
};

// What a WKWebView host asks beyond the extension's requests, since it has no webRequest log, no executeScript and no Accessibility tree to press.
export type HostRequest =
  // The newest limit loads whose URL contains pattern, oldest first; matched counts them before limit.
  | { op: "resources"; pattern: string | null; limit: number }
  // The body the fetch and XMLHttpRequest capture kept for the load with that id; record is null for any other kind of load.
  | { op: "resourceBody"; id: number }
  // A ref for the element at a viewport point, CSS px.
  | { op: "refAt"; left: number; top: number }
  // The body of an async function that returns the code's last expression.
  | { op: "replBody"; code: string };

export type HostResponse =
  | { ok: true; resources: Resource[]; matched: number }
  | { ok: true; capturing: boolean; record: BodyRecord | null }
  | { ok: true; ref: number }
  | { ok: true; body: string };

let methods = ["GET", "POST", "PUT", "PATCH", "DELETE"];

performance.setResourceTimingBufferSize(2000);

function listResources() {
  let entries = [
    ...performance.getEntriesByType("navigation"),
    ...performance.getEntriesByType("resource"),
  ] as PerformanceResourceTiming[];
  return entries.map((entry, id) => ({
    id,
    url: entry.name,
    kind: entry.initiatorType,
    status: entry.responseStatus || null,
    time: Math.round(performance.timeOrigin + entry.startTime),
    durationMs: Math.round(entry.duration),
  }));
}

// The body the capture kept for a load, found by trying each method, since resource timing does not say which one a load used.
function recordFor(resource: Resource) {
  let capturing = false;

  for (let method of methods) {
    let answer = takeBody(resource.url, method, resource.time);
    capturing = answer.capturing;

    if (answer.record) return answer;
  }

  return { ok: true as const, capturing, record: null };
}

let captured = new Set(["fetch", "xmlhttprequest"]);

function handleHost(request: HostRequest): HostResponse | Failure {
  if (request.op === "resources") {
    let pattern = request.pattern;
    let kept = listResources().filter(
      (resource) => pattern === null || resource.url.includes(pattern),
    );
    // WebKit's resource timing has no responseStatus, so a fetch or XMLHttpRequest call takes its status from the capture.
    let resources = kept.slice(-request.limit).map((resource) => ({
      ...resource,
      status:
        resource.status ??
        (captured.has(resource.kind)
          ? (recordFor(resource).record?.status ?? null)
          : null),
    }));
    return { ok: true, resources, matched: kept.length };
  }

  if (request.op === "resourceBody") {
    let resource = listResources()[request.id];

    if (!resource)
      return {
        ok: false,
        error: `no request has id ${request.id}`,
        code: "invalid_argument",
      };

    return recordFor(resource);
  }

  if (request.op === "refAt") {
    let element = deepElementFromPoint(request);

    if (!element)
      return {
        ok: false,
        error: `nothing is at (${request.left}, ${request.top})`,
        code: "invalid_argument",
      };

    return { ok: true, ref: refFor(element) };
  }

  return { ok: true, body: replBody(request.code) };
}

let hostOps = new Set(["resources", "resourceBody", "refAt", "replBody"]);

(globalThis as { safaripilot?: unknown }).safaripilot = async (
  request: ContentRequest | HostRequest,
): Promise<ContentResponse | HostResponse> => {
  if (!hostOps.has(request.op))
    return (await page.handle!(request as ContentRequest))!;

  try {
    return handleHost(request as HostRequest);
  } catch (error) {
    // replBody throws its failure for code that does not parse.
    return (
      failureFrom(error) ?? {
        ok: false,
        error: `${request.op} failed: ${error instanceof Error ? error.message : String(error)}`,
        code: "failed",
      }
    );
  }
};
