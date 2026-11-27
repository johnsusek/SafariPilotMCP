import AppKit
import SwiftUI

@main
struct SafariPilotApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  @AppStorage("showInMenuBar") private var showInMenuBar = true
  @AppStorage("activityErrorsOnly") private var errorsOnly = false
  @AppStorage("helpTopic") private var helpTopic = Help.titles[0]
  @Environment(\.openWindow) private var openWindow

  var body: some Scene {
    MenuBarExtra(isInserted: $showInMenuBar) {
      MenuBarMenu(model: delegate.model)
    } label: {
      Image("MenuBarLogo")
    }
    // Lives on the scene, not a view, so reopening still works with the menu bar icon hidden.
    .onChange(of: delegate.openMain, initial: true) { _, open in
      guard open else { return }

      delegate.openMain = false
      openWindow(id: "main")
      NSApp.activate()
    }

    Window("SafariPilot", id: "main") {
      MainView(model: delegate.model)
    }
    .defaultSize(width: 780, height: 580)
    .defaultLaunchBehavior(.suppressed)
    .commands {
      CommandGroup(replacing: .help) {
        Button("SafariPilot Help") { openWindow(id: "help") }
          .keyboardShortcut("?")
        Divider()
        ForEach(Help.topics) { topic in
          Button(topic.title) {
            helpTopic = topic.id
            openWindow(id: "help")
          }
        }
      }
      CommandGroup(after: .appInfo) {
        Button("Check for Updates…") { delegate.model.updates.check() }
          .disabled(!delegate.model.updates.canCheck)
      }
      CommandMenu("Bridge") {
        Button("Request Accessibility Access") { delegate.model.requestAccessibility() }
          .disabled(delegate.model.axTrusted)
        Button("Open Extension Settings") { Task { await delegate.model.openExtensionSettings() } }
        Divider()
        SetUpClientMenu(model: delegate.model)
        Divider()
        Button("Clear Log") { delegate.model.clearLog() }
          .keyboardShortcut("k")
          .disabled(delegate.model.log.isEmpty)
        Toggle("Show Errors Only", isOn: $errorsOnly)
        Toggle("Keep Log Between Launches", isOn: Bindable(delegate.model).retainLog)
      }
    }

    Window("SafariPilot Help", id: "help") {
      HelpView()
    }
    .defaultSize(width: 760, height: 540)
    .defaultLaunchBehavior(.suppressed)
  }
}

/// Lives in the menu bar with no Dock icon; the bridge must keep serving the CLI with the status window closed.
@Observable final class AppDelegate: NSObject, NSApplicationDelegate {
  @MainActor let model = AppModel()
  var openMain = false

  /// The window opens at launch only while setup is unfinished, so a login or CLI launch stays out of the way.
  func applicationDidFinishLaunching(_: Notification) {
    MainActor.assumeIsolated {
      model.start()
      openMain = !model.axTrusted
    }
  }

  func applicationWillTerminate(_: Notification) {
    MainActor.assumeIsolated { model.saveLog() }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false }

  /// Opening the app again from Finder or Spotlight shows the status window.
  func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
    openMain = true
    return false
  }
}

private struct SetUpClientMenu: View {
  let model: AppModel

  var body: some View {
    Menu("Set Up Client") {
      ForEach(ClientSetup.Client.allCases) { client in
        Button(client == .claudeCode ? "Copy Claude Code Command" : "\(client.rawValue)…") { model.setUp(client) }
          .disabled(model.status[client, default: .missing] != .missing)
      }
      Divider()
      Button("Copy Config JSON") { model.copyConfigJSON() }
    }
  }
}

private struct MenuBarMenu: View {
  let model: AppModel
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    @Bindable var model = model
    if !model.axTrusted {
      Button("Grant Accessibility…", systemImage: "exclamationmark.triangle.fill") { model.requestAccessibility() }
    }

    if model.extensionEnabled != true {
      Button("Enable Safari Extension…", systemImage: "exclamationmark.triangle.fill") { Task { await model.openExtensionSettings() } }
    }

    if model.setupIssues > 0 { Divider() }

    Toggle("Enable MCP Server", isOn: $model.serverEnabled)
    Divider()
    SetUpClientMenu(model: model)
    Divider()
    Button("Check for Updates…") { model.updates.check() }
      .disabled(!model.updates.canCheck)
    Button("Settings…") {
      openWindow(id: "main")
      NSApp.activate()
    }
    .keyboardShortcut(",")
    Button("Help") {
      openWindow(id: "help")
      NSApp.activate()
    }
    Button("About") {
      NSApp.orderFrontStandardAboutPanel()
      NSApp.activate()
    }
    Button("Quit") { NSApp.terminate(nil) }
      .keyboardShortcut("q")
  }
}
