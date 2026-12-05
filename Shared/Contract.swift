/// Mirrors of web/src/shared/commands.ts and protocol.ts. Result structs omit `ok`; Commands checks it before decoding.
struct CSSRect: Codable, Sendable, Equatable {
  let left: Double
  let top: Double
  let width: Double
  let height: Double
}

struct CSSPoint: Codable, Sendable, Equatable {
  let left: Double
  let top: Double
}

struct TabInfo: Codable, Sendable, Equatable {
  let id: Int
  let windowId: Int
  let active: Bool
  let url: String
  let title: String
  let windowFrame: CSSRect?
  let openerId: Int?
  /// Opened by tab_create or by such a tab, so SafariPilot closes it once no live session owns it.
  let pilot: Bool

  var line: String { "\(active ? "*" : " ") \(id) w\(windowId) \(shownURL) \(title)\(openerId.map { " (opened by \($0))" } ?? "")" }
}

struct ElementInfo: Codable, Sendable, Equatable {
  let ref: PageRef
  let tag: String
  let role: String
  let name: String
  let rect: CSSRect
  let inViewport: Bool
  let disabled: Bool?

  /// As find lists it, such as `[12] button "Sign in" <button> (offscreen)`.
  var line: String { "[\(ref)] \(role)\(name.isEmpty ? "" : " \"\(name)\"") <\(tag)>\(inViewport ? "" : " (offscreen)")\(disabled == true ? " (disabled)" : "")" }
}

struct LoggedEvent: Codable, Sendable, Equatable {
  let type: String
  let isTrusted: Bool
  let ref: PageRef?
  let target: String
  let time: Double
  let detail: String
  let count: Int
  /// Path of the frame that logged it, "" for the top frame.
  let frame: String
  /// Set when events were read with a watch on this frame: whether the event hit the watched element, one of its labels or an ancestor of it.
  let onTarget: Bool?
}

struct PingResult: Codable, Sendable { let url: String; let title: String }
struct SnapshotResult: Codable, Sendable { let url: String; let title: String; let viewport: Viewport; let elements: [ElementInfo] }
/// Rects are in top-frame CSS px; sandboxed means the element's frame is sandboxed without allow-scripts, so no page listener can confirm a click or key there.
struct LocateResult: Codable, Sendable { let ref: PageRef; let rect: CSSRect; let point: CSSPoint; let hitsTarget: Bool; let covered: Bool; let hitDescription: String; let link: Bool; let viewport: Viewport; let sandboxed: Bool }
/// target is what the events went to; dispatched lists their types in order, canceled when a page listener called preventDefault; focused is the active element afterwards.
struct SyntheticClickResult: Codable, Sendable {
  struct Dispatched: Codable, Sendable { let type: String; let canceled: Bool }

  let ref: PageRef
  let target: String
  let dispatched: [Dispatched]
  let focused: String
}
/// source is what the drag started from and target where it ended; html5 says dragstart ran uncanceled and dropped that a canceled dragover let drop fire; dispatched merges runs of one event type, canceled when any was.
struct DragResult: Codable, Sendable {
  struct Dispatched: Codable, Sendable { let type: String; let canceled: Bool; let count: Int }

  let ref: PageRef
  let to: PageRef
  let source: String
  let target: String
  let html5: Bool
  let dropped: Bool
  let dispatched: [Dispatched]
}
/// focused is the active element; taken says ref or an ancestor below body took focus, which Safari refuses in a cross-origin frame that has had no real click.
struct FocusResult: Codable, Sendable { let ref: PageRef; let focused: String; let taken: Bool }
/// target had focus when the first press went out and focused has it after; per press, canceled when a listener called preventDefault, and action the browser default that ran, nil when none applies.
struct KeysResult: Codable, Sendable {
  struct Press: Codable, Sendable { let key: String; let canceled: Bool; let action: String? }

  let target: String
  let presses: [Press]
  let focused: String
}
/// via says whether a file input took the files or they were dropped on target; files are read back from the page; dispatched lists the events in order, canceled when a listener called preventDefault.
struct UploadResult: Codable, Sendable {
  enum Via: String, Codable, Sendable { case input, drop }
  struct Sent: Codable, Sendable, Equatable { let name: String; let size: Int; let type: String }

  let ref: PageRef
  let target: String
  let via: Via
  let files: [Sent]
  let dispatched: [SyntheticClickResult.Dispatched]
}
/// Events from every frame. origin is the top frame's performance.timeOrigin and origins each answering frame's, keyed by frame path; a different origin between two reads means that frame navigated or reloaded. busy lists frames that did not answer in time, which are not gone.
struct EventsResult: Codable, Sendable {
  let events: [LoggedEvent]
  let origin: Double
  let origins: [String: Double]
  let busy: [String]

  /// Whether a frame answered with another document than in before, or is gone; a busy frame is neither.
  func replaced(_ frame: String, since before: EventsResult) -> Bool { !busy.contains(frame) && origins[frame] != before.origins[frame] }

  /// Refuses an action whose frame this read, taken before it, did not reach: a busy frame may answer a retry, while one that could not be read is gone or navigated.
  func requireAnswered(_ frame: String, so consequence: String) throws {
    guard origins[frame] == nil else { return }
    guard busy.contains(frame) else { throw Failure(.staleRef, "the frame of iframe \(frame) could not be read, so \(consequence)") }

    throw Failure(.pageBusy, "the frame of iframe \(frame) did not answer within 2 s, so \(consequence)")
  }
}
/// listbox is a select shown as a list (multiple or size over 1); date, time and datetime-local are inputs WebKit draws as separate typed fields; slider is a range input or role=slider; checked is set for checkbox and radio, selectedIndex and options for both select kinds, min and max for a slider when known.
enum ControlKind: String, Codable, Sendable { case text, checkbox, radio, select, listbox, date, time, dateTimeLocal = "datetime-local", color, slider, other }
struct SelectOption: Codable, Sendable, Equatable { let value: String; let label: String; let disabled: Bool }
struct InspectResult: Codable, Sendable {
  let ref: PageRef
  let hover: Bool
  let value: String?
  let secure: Bool
  let kind: ControlKind
  let checked: Bool?
  let selectedIndex: Int?
  let options: [SelectOption]?
  let min: Double?
  let max: Double?
}
/// above and below, for a viewport read, are how far left-out content reaches past the top and bottom of the view, CSS px.
struct ReadPageResult: Codable, Sendable {
  let url: String
  let title: String
  let viewport: Viewport
  let text: String
  let truncated: Bool
  let above: Int?
  let below: Int?

  /// What a viewport read left out, so the caller knows whether and which way to scroll; nil for a whole-page read.
  var leftOut: String? {
    guard let above, let below else { return nil }
    guard above > 0 || below > 0 else { return "(viewport only; nothing above or below)" }

    return "(viewport only; \(above) px above and \(below) px below left out)"
  }
}
struct FindResult: Codable, Sendable { let matches: [ElementInfo] }
/// The only exact name match over the frames find reads, else the only match, else nil; matched counts every match, exact the exact ones, and candidates are the first 20 when match is nil, exact ones first.
struct TargetResult: Codable, Sendable {
  let match: ElementInfo?
  let matched: Int
  let exact: Int
  let candidates: [ElementInfo]

  /// Why nothing was picked; several matches are listed with their refs, so the call can be retried with one.
  func failure(for target: ElementTarget) -> Failure {
    guard matched > 0 else { return Failure(.notActionable, "nothing on the page matches \(target), so nothing was done") }

    let exactly = exact > 1 ? ", \(exact) of them by exact name" : ""
    let more = matched > candidates.count ? ["and \(matched - candidates.count) more"] : []
    let lines = ["\(target) matches \(matched) elements\(exactly), so nothing was done; pass one's ref, or a name and role only one matches:"] + candidates.map(\.line) + more
    return Failure(.invalidArgument, lines.joined(separator: "\n"))
  }
}
/// One wait look: the first match, top frame first, with the text it shows; pending says why the page could not be read yet (no content script, mid-navigation), and url and title are then nil.
struct WaitResult: Codable, Sendable {
  struct Match: Codable, Sendable, Equatable { let ref: PageRef; let tag: String; let role: String; let text: String; let inViewport: Bool }

  let url: String?
  let title: String?
  let match: Match?
  let pending: String?
}
struct PageTextResult: Codable, Sendable { let url: String; let title: String; let text: String; let truncated: Bool }
/// container is the scrolled box's own offset when it is not the page.
struct ScrollResult: Codable, Sendable { let moved: Bool; let viewport: Viewport; var container: ScrollOffset? }
struct ScrollOffset: Codable, Sendable { let left: Double; let top: Double }
struct TabsResult: Codable, Sendable { let tabs: [TabInfo] }
/// A background or content failure as it comes over the wire: error is the text, code what the caller does about it.
struct PageFailure: Codable, Sendable, Equatable {
  let code: ErrorCode
  let error: String
}
/// loading is true when a created tab was still loading after the background's load timeout; access is set when Safari held the loaded tab behind its website access prompt, and tab is then as known before the load.
struct TabResult: Codable, Sendable { let tab: TabInfo; var loading: Bool?; var access: PageFailure? }
/// Where a tab is after an action: navigation is load when it started loading (loading: still loading at the 15 s cap), sameDocument when only its address changed.
struct SettleResult: Codable, Sendable {
  enum Navigation: String, Codable, Sendable { case none, load, sameDocument }

  let tab: TabInfo
  let navigation: Navigation
  let loading: Bool

  /// A load in a frame alone keeps the tab's address, so the tab's own page moved only when its top document was replaced or a load or address change left a new address.
  func moved(from url: String, replaced: Bool) -> Bool { replaced || (navigation != .none && tab.url != url) }

  var line: String { "landed on \(tab.shownURL) \"\(tab.title)\"\(loading ? ", still loading after 15 s" : "")" }
}
/// closedWindow is the window that closed with its last tab.
struct ClosedResult: Codable, Sendable { let closed: Int; let closedWindow: Int? }
struct ScreenshotResult: Codable, Sendable { let dataUrl: String; let tab: TabInfo }
/// One console message: level is log, info, warn, error, debug or exception (an uncaught error or unhandled rejection); time is epoch ms, url the frame's document when logged, source the caller's url:line:column when known, frame the frame's path, "" for the top one.
struct ConsoleEntry: Codable, Sendable, Equatable { let level: String; let text: String; let time: Double; let url: String; let source: String?; let frame: String }
/// Messages from every frame read, oldest first; matched counts matches before limit, dropped the oldest messages each frame's full buffer let go, keyed by frame path, and unread the frames whose console could not be read.
struct ConsoleResult: Codable, Sendable {
  struct Unread: Codable, Sendable, Equatable { let path: String; let label: String; let reason: String }

  let entries: [ConsoleEntry]
  let matched: Int
  let dropped: [String: Int]
  let unread: [Unread]
}
struct NetworkHeader: Codable, Sendable, Equatable { let name: String; let value: String }
/// One request from webRequest: time is epoch ms when it started, frameId the frame that made it (0 the top one), status nil until a response, duration ms until it completed,
/// redirected or failed (nil while pending), redirect the URL it was sent on to, error why it failed. Secrets in URLs and header values come as [hidden].
struct NetworkEntry: Codable, Sendable, Equatable {
  let id: String
  let frameId: Int
  let method: String
  let url: String
  let type: String
  let time: Double
  let status: Int?
  let statusLine: String
  let fromCache: Bool
  let duration: Double?
  let redirect: String?
  let error: String?
}
/// matched counts matches before limit, dropped the oldest requests the tab's full log let go since the last clear.
struct NetworkResult: Codable, Sendable {
  let entries: [NetworkEntry]
  let matched: Int
  let dropped: Int
}
/// Headers are nil when webRequest gave none; bodies is nil when no fetch or XMLHttpRequest call was recorded for the request, and bodyNote says why.
struct NetworkRequestResult: Codable, Sendable {
  struct Request: Codable, Sendable {
    let id: String
    let frameId: Int
    let method: String
    let url: String
    let type: String
    let time: Double
    let status: Int?
    let statusLine: String
    let fromCache: Bool
    let duration: Double?
    let redirect: String?
    let error: String?
    let requestHeaders: [NetworkHeader]?
    let responseHeaders: [NetworkHeader]?
  }
  /// note says why responseBody is nil (still loading, not text, failed); truncated that the response was cut.
  struct Bodies: Codable, Sendable { let requestBody: String?; let responseBody: String?; let contentType: String; let truncated: Bool; let note: String? }

  let request: Request
  let bodies: Bodies?
  let bodyNote: String?
}
/// json is the code's last expression as JSON, nil when it has none (undefined, a function or a symbol).
struct JavascriptResult: Codable, Sendable { let json: String? }

enum ReadFilter: String, Codable, Sendable { case interactive, all }
enum TextFormat: String, Codable, Sendable, CaseIterable { case text, markdown }
enum HistoryDirection: String, Codable, Sendable { case back, forward }

enum ContentRequest: Equatable, Sendable {
  enum Mark: String, Sendable { case click, type }

  case ping
  case snapshot
  /// mark draws where the action about to run lands, for the person watching the pilot window.
  case locate(ref: PageRef, mark: Mark?)
  /// watch is the ref an action targets: its frame is always read and its events carry onTarget.
  case events(clear: Bool, arm: Bool, watch: PageRef?)
  case inspect(ref: PageRef)
  /// Sets a color, range, date, time or datetime-local input from the page script, firing untrusted input and change events; answers with inspect's read-back.
  case setValue(ref: PageRef, value: String)
  /// Picks a select's option by index from the page script instead of its native menu, firing untrusted input and change events; answers with inspect's read-back.
  case selectOption(ref: PageRef, index: Int)
  /// Fires untrusted input and change on a field AX set without them (WebKit's password field); answers with inspect's read-back.
  case announceInput(ref: PageRef)
  /// Presses keys as untrusted events at the focused element (after focusing ref when given) and runs each press's browser default unless a listener canceled it.
  case keys(ref: PageRef?, presses: [KeyChord])
  /// Focuses ref, or its nearest ancestor that takes focus, with element.focus(); AXFocused would make a background Safari ask to come forward.
  case focus(ref: PageRef)
  /// Dispatches untrusted pointer and mouse events for the click at the element's center and focuses as a press would.
  case syntheticClick(ref: PageRef, action: ClickAction, modifiers: [KeyChord.Modifier])
  /// Presses ref and drags to the center of to, in the same frame, as untrusted events: an HTML5 drag from a draggable element, else pointer and mouse moves.
  case drag(ref: PageRef, to: PageRef)
  /// Gives a file input (ref, a label for one, or the only one inside ref) the files and fires untrusted input and change, or drops them on any other element.
  case upload(ref: PageRef, files: [UploadFile])
  /// viewport keeps only what shows in the view, in every frame read.
  case readPage(filter: ReadFilter, maxChars: Int, ref: PageRef?, depth: Int?, viewport: Bool)
  case find(name: String, role: String)
  /// Every frame's matches for an action that names its target instead of giving a ref, and the one the background picks.
  case target(name: String, role: String)
  case waitFor(WaitCondition)
  /// ref limits the text to that element and the frames inside it.
  case pageText(maxChars: Int, format: TextFormat, ref: PageRef?)
  case scroll(ref: PageRef?, left: Double, top: Double)
  case scrollIntoView(ref: PageRef)
  /// The newest limit console messages, of errors and exceptions only when onlyErrors, whose text matches pattern (a case-insensitive JavaScript regular expression); clear empties every read frame's buffer afterwards.
  case console(onlyErrors: Bool, pattern: String?, limit: Int, clear: Bool)
  /// Before an action on ref (the focused element when nil): the top frame and ref's frame keep their rendered trees and watch for changes.
  case diffStart(ref: PageRef?)
  /// After it: what those frames changed, waiting up to waitMs for them to settle, cut at maxChars.
  case diff(ref: PageRef?, waitMs: Int, maxChars: Int)

  var json: [String: JSONValue] {
    switch self {
    case .ping: ["op": "ping"]
    case .snapshot: ["op": "snapshot"]
    case let .locate(ref, mark): ["op": "locate", "ref": .string(ref.description), "mark": mark.map { .string($0.rawValue) } ?? .null]
    case let .events(clear, arm, watch): ["op": "events", "clear": .bool(clear), "arm": .bool(arm), "watch": watch.map { .string($0.description) } ?? .null]
    case let .inspect(ref): ["op": "inspect", "ref": .string(ref.description)]
    case let .setValue(ref, value): ["op": "setValue", "ref": .string(ref.description), "value": .string(value)]
    case let .selectOption(ref, index): ["op": "selectOption", "ref": .string(ref.description), "index": .number(Double(index))]
    case let .announceInput(ref): ["op": "announceInput", "ref": .string(ref.description)]
    case let .keys(ref, presses):
      [
        "op": "keys", "ref": ref.map { .string($0.description) } ?? .null,
        "presses": .array(presses.map { .object(["key": .string($0.key), "character": $0.character.map { .string($0) } ?? .null, "modifiers": .array($0.modifiers.map { .string($0.rawValue) })]) }),
      ]
    case let .focus(ref): ["op": "focus", "ref": .string(ref.description)]
    case let .syntheticClick(ref, action, modifiers): ["op": "syntheticClick", "ref": .string(ref.description), "action": .string(action.rawValue), "modifiers": .array(modifiers.map { .string($0.rawValue) })]
    case let .drag(ref, to): ["op": "drag", "ref": .string(ref.description), "to": .string(to.description)]
    case let .upload(ref, files): ["op": "upload", "ref": .string(ref.description), "files": .array(files.map { .object(["name": .string($0.name), "mimeType": .string($0.mimeType), "lastModified": .number($0.lastModified), "data": .string($0.data)]) })]
    case let .readPage(filter, maxChars, ref, depth, viewport): ["op": "readPage", "filter": .string(filter.rawValue), "maxChars": .number(Double(maxChars)), "ref": ref.map { .string($0.description) } ?? .null, "depth": depth.map { .number(Double($0)) } ?? .null, "viewport": .bool(viewport)]
    case let .find(name, role): ["op": "find", "name": .string(name), "role": .string(role)]
    case let .target(name, role): ["op": "target", "name": .string(name), "role": .string(role)]
    case let .waitFor(.text(text)): ["op": "waitFor", "text": .string(text), "selector": .null]
    case let .waitFor(.selector(selector)): ["op": "waitFor", "text": .null, "selector": .string(selector)]
    case let .pageText(maxChars, format, ref): ["op": "pageText", "maxChars": .number(Double(maxChars)), "format": .string(format.rawValue), "ref": ref.map { .string($0.description) } ?? .null]
    case let .scroll(ref, left, top): ["op": "scroll", "ref": ref.map { .string($0.description) } ?? .null, "left": .number(left), "top": .number(top)]
    case let .scrollIntoView(ref): ["op": "scrollIntoView", "ref": .string(ref.description)]
    case let .console(onlyErrors, pattern, limit, clear): ["op": "console", "onlyErrors": .bool(onlyErrors), "pattern": pattern.map { .string($0) } ?? .null, "limit": .number(Double(limit)), "clear": .bool(clear)]
    case let .diffStart(ref): ["op": "diffStart", "ref": ref.map { .string($0.description) } ?? .null]
    case let .diff(ref, waitMs, maxChars): ["op": "diff", "ref": ref.map { .string($0.description) } ?? .null, "waitMs": .number(Double(waitMs)), "maxChars": .number(Double(maxChars))]
    }
  }
}

/// App to background; a nil tabId is sent as null, meaning the active tab of the last focused window.
enum BackgroundCommand: Equatable, Sendable {
  case content(tabId: Int?, request: ContentRequest)
  case tabs
  case tab(tabId: Int?)
  /// windowId is the session's own window, or nil for a new one; the tab must land in a window holding only it and own, the session's other tabs.
  case tabCreate(url: String?, safariFrontmost: Bool, windowId: Int?, own: [Int])
  case tabSelect(tabId: Int)
  case tabClose(tabId: Int)
  /// Closes each tab that is still open, for sessions that ended.
  case closeTabs(tabIds: [Int])
  case navigate(tabId: Int?, url: String)
  case history(tabId: Int?, direction: HistoryDirection)
  case settle(tabId: Int, url: String, watchMs: Int)
  case screenshot(tabId: Int?)
  case resize(tabId: Int?, width: Int, height: Int)
  case frames(tabId: Int?)
  case javascript(tabId: Int?, code: String, frame: PageRef?)
  case network(tabId: Int?, urlPattern: String?, limit: Int, clear: Bool)
  case networkRequest(tabId: Int?, requestId: String)
  case pageFetch(tabId: Int?, request: PageFetchRequest)

  var json: [String: JSONValue] {
    let id = { (tabId: Int?) in tabId.map { JSONValue.number(Double($0)) } ?? .null }

    switch self {
    case let .content(tabId, request): return ["type": "content", "tabId": id(tabId), "request": .object(request.json)]
    case .tabs: return ["type": "tabs"]
    case let .tab(tabId): return ["type": "tab", "tabId": id(tabId)]
    case let .tabCreate(url, safariFrontmost, windowId, own): return ["type": "tabCreate", "url": url.map { .string($0) } ?? .null, "safariFrontmost": .bool(safariFrontmost), "windowId": id(windowId), "own": .array(own.map { .number(Double($0)) })]
    case let .tabSelect(tabId): return ["type": "tabSelect", "tabId": id(tabId)]
    case let .tabClose(tabId): return ["type": "tabClose", "tabId": id(tabId)]
    case let .closeTabs(tabIds): return ["type": "closeTabs", "tabIds": .array(tabIds.map { .number(Double($0)) })]
    case let .navigate(tabId, url): return ["type": "navigate", "tabId": id(tabId), "url": .string(url)]
    case let .history(tabId, direction): return ["type": "history", "tabId": id(tabId), "direction": .string(direction.rawValue)]
    case let .settle(tabId, url, watchMs): return ["type": "settle", "tabId": id(tabId), "url": .string(url), "watchMs": .number(Double(watchMs))]
    case let .screenshot(tabId): return ["type": "screenshot", "tabId": id(tabId)]
    case let .resize(tabId, width, height): return ["type": "resize", "tabId": id(tabId), "width": .number(Double(width)), "height": .number(Double(height))]
    case let .frames(tabId): return ["type": "frames", "tabId": id(tabId)]
    case let .javascript(tabId, code, frame): return ["type": "javascript", "tabId": id(tabId), "code": .string(code), "frame": frame.map { .string($0.description) } ?? .null]
    case let .network(tabId, urlPattern, limit, clear): return ["type": "network", "tabId": id(tabId), "urlPattern": urlPattern.map { .string($0) } ?? .null, "limit": .number(Double(limit)), "clear": .bool(clear)]
    case let .networkRequest(tabId, requestId): return ["type": "networkRequest", "tabId": id(tabId), "requestId": .string(requestId)]
    case let .pageFetch(tabId, request): return ["type": "pageFetch", "tabId": id(tabId), "request": request.json]
    }
  }

  var type: String { json["type"]?.string ?? "?" }
}
