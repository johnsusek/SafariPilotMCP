import ServiceManagement
import SwiftUI

struct GeneralView: View {
  let model: AppModel
  @AppStorage("showInMenuBar") private var showInMenuBar = true

  var body: some View {
    Form {
      Section {
        Toggle(isOn: Binding(get: { model.loginItem == .enabled }, set: { model.setLaunchAtLogin($0) })) {
          Text("Launch at Login")
          Text("Opens SafariPilot when you log in, so clients can reach Safari.")
        }

        if model.loginItem == .requiresApproval {
          LabeledContent {
            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
          } label: {
            Text("Needs Approval")
            Text("Allow SafariPilot in System Settings.")
          }
        }

        Toggle(isOn: $showInMenuBar) {
          Text("Show in Menu Bar")
          Text("If the icon is hidden, open SafariPilot again to return here.")
        }

        Toggle("Check for Updates Automatically", isOn: Bindable(model.updates).automatic)
      }

      Section("Status") {
        LabeledContent {
          if !model.axTrusted { Button("Grant…") { model.requestAccessibility() }.buttonStyle(.borderedProminent) }
        } label: {
          StatusLabel(title: "Accessibility", detail: model.axTrusted ? "Granted" : "Not granted", ok: model.axTrusted)
        }
        LabeledContent {
          if model.extensionEnabled == true {
            Button("Safari Settings…") { Task { await model.openExtensionSettings() } }
          } else {
            Button("Safari Settings…") { Task { await model.openExtensionSettings() } }.buttonStyle(.borderedProminent)
          }
        } label: {
          StatusLabel(title: "Safari Extension", detail: model.extensionState.capitalized, ok: model.extensionEnabled == true)
        }
        LabeledContent {
          Text(model.build ?? "None").textSelection(.enabled)
        } label: {
          Text("Build")

          if let mismatch = model.buildMismatch {
            Text(mismatch.description).foregroundStyle(.red).textSelection(.enabled)
          } else {
            Text(model.extensionBuild == nil ? "Extension not seen yet" : "Extension matches")
          }
        }
        TimelineView(.periodic(from: .now, by: 1)) { context in
          LabeledContent {
            Text(model.transport.listening ? "127.0.0.1:\(String(Wire.port))" : "Down \(model.transport.listenError ?? "")").textSelection(.enabled)
          } label: {
            Text("Bridge")
            Text(backgroundState(now: context.date))
          }
        }
      }
    }
    .formStyle(.grouped)
  }

  private func backgroundState(now: Date) -> String {
    let transport = model.transport
    let seen = transport.lastSeen.map { "seen \(Int(now.timeIntervalSince($0)))s ago" } ?? "never seen"
    return transport.openPollCount > 0 ? "Extension reachable, \(seen)" : "Extension not reachable, \(seen)"
  }
}

private struct StatusLabel: View {
  let title: String
  let detail: String
  let ok: Bool

  var body: some View {
    if ok {
      Text(title)
      Text(detail)
    } else {
      Label { Text(title) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
      Text(detail).foregroundStyle(.orange)
    }
  }
}
