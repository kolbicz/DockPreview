import ServiceManagement
import SwiftUI

/// User preferences, stored in UserDefaults and read each time a preview is shown.
enum Settings {
    static let hoverDelayKey = "hoverDelay"
    static let thumbWidthKey = "thumbWidth"
    static let maxRowsKey = "maxRows"
    static let peekKey = "peekOnHover"
    static let dragKey = "dragAndDrop"
    static let liveKey = "liveThumbnails"
    static let diagnosticsKey = "diagnostics"

    private static var defaults: UserDefaults { .standard }

    static var hoverDelay: TimeInterval { defaults.object(forKey: hoverDelayKey) as? Double ?? 0.25 }
    static var peekOnHover: Bool { defaults.object(forKey: peekKey) as? Bool ?? true }
    static var dragAndDrop: Bool { defaults.object(forKey: dragKey) as? Bool ?? true }
    static var liveThumbnails: Bool { defaults.object(forKey: liveKey) as? Bool ?? true }
    static var diagnostics: Bool { defaults.bool(forKey: diagnosticsKey) }
    static var maxRows: Int { max(1, defaults.object(forKey: maxRowsKey) as? Int ?? 2) }
    /// Largest thumbnail size in points (16:10 box; windows are fitted into it).
    static var maxThumb: CGSize {
        let width = defaults.object(forKey: thumbWidthKey) as? Double ?? 240
        return CGSize(width: width, height: (width * 0.625).rounded())
    }
}

struct SettingsView: View {
    @AppStorage(Settings.hoverDelayKey) private var hoverDelay = 0.25
    @AppStorage(Settings.thumbWidthKey) private var thumbWidth = 240.0
    @AppStorage(Settings.maxRowsKey) private var maxRows = 2
    @AppStorage(Settings.peekKey) private var peekOnHover = true
    @AppStorage(Settings.dragKey) private var dragAndDrop = true
    @AppStorage(Settings.liveKey) private var liveThumbnails = true
    @AppStorage(Settings.diagnosticsKey) private var diagnostics = false
    @State private var copied = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Previews") {
                Picker("Preview size", selection: $thumbWidth) {
                    Text("Small").tag(160.0)
                    Text("Medium").tag(240.0)
                    Text("Large").tag(320.0)
                }
                Picker("Maximum rows", selection: $maxRows) {
                    Text("1").tag(1)
                    Text("2").tag(2)
                    Text("3").tag(3)
                }
                .pickerStyle(.segmented)
                LabeledContent("Delay before showing") {
                    HStack {
                        Slider(value: $hoverDelay, in: 0...1, step: 0.05)
                        Text(String(format: "%.2f s", hoverDelay))
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }
            Section {
                Toggle("Show the window when hovering its preview", isOn: $peekOnHover)
                Toggle("Show previews while dragging", isOn: $dragAndDrop)
                Toggle("Live previews (update every second)", isOn: $liveThumbnails)
            } footer: {
                Text("Hovering only shows the window; click the preview to switch to it. While dragging a file or text, pause on a preview to bring that window forward, then drop into it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            } footer: {
                Text("With the Dock on the left or right, rows become columns. Previews shrink when they would not fit on the screen otherwise.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Diagnostic logging", isOn: $diagnostics)
                    .onChange(of: diagnostics) { _, enabled in
                        if !enabled { Diagnostics.clear() }
                    }
                LabeledContent(copied ? "Copied to the clipboard" : "Reproduce the problem, then copy the log") {
                    Button("Copy Log") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Diagnostics.report(), forType: .string)
                        copied = true
                    }
                    .disabled(!diagnostics)
                }
            } header: {
                Text("Support")
            } footer: {
                Text("Records which apps you hover in the Dock, how many windows they have and where the pointer is. No window titles or contents. The log stays on this Mac until you copy it, and is cleared when you turn logging off or quit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize()
    }
}
