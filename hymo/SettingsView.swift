import ServiceManagement
import Sparkle
import SwiftUI

// MARK: - 설정 창을 다른 앱 위로 띄우는 구성기

/// accessory(메뉴바) 앱이라 설정 창이 다른 앱 뒤로 숨는 경우가 있어,
/// 창을 잡아 floating 레벨로 올리고 맨 앞으로 가져온다.
private struct SettingsWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = _ConfiguratorView()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class _ConfiguratorView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.level = .floating
            window.collectionBehavior.insert(.canJoinAllSpaces)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }
}

struct SettingsView: View {
    var updaterViewModel: UpdaterViewModel
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @AppStorage(MemoFont.sizeKey) private var fontSize: Double = MemoFont.defaultSize

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "v\(version) (\(build))"
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        do {
                            if newValue {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }

            Section {
                HStack(spacing: 8) {
                    Image(systemName: "textformat.size.smaller")
                        .foregroundStyle(.secondary)
                    Slider(value: $fontSize, in: MemoFont.minSize...MemoFont.maxSize, step: 1)
                    Image(systemName: "textformat.size.larger")
                        .foregroundStyle(.secondary)
                    Text("\(Int(fontSize))pt")
                        .monospacedDigit()
                        .frame(width: 36, alignment: .trailing)
                }
                Text("가나다 ABC 123")
                    .font(.system(size: fontSize))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if fontSize != MemoFont.defaultSize {
                    Button("Reset to Default") { fontSize = MemoFont.defaultSize }
                }
            } header: {
                Text("Font Size")
            } footer: {
                Text("Shortcut in the memo panel: ⌘+ / ⌘− / ⌘0")
            }

            Section("Updates") {
                Toggle("Automatically Check for Updates", isOn: Binding(
                    get: { updaterViewModel.updaterController.updater.automaticallyChecksForUpdates },
                    set: { updaterViewModel.updaterController.updater.automaticallyChecksForUpdates = $0 }
                ))
                Button("Check for Updates…") {
                    updaterViewModel.checkForUpdates()
                }
                .disabled(!updaterViewModel.canCheckForUpdates)
            }

            Section {
                Link(destination: URL(string: "https://hyson.kr/contact")!) {
                    HStack {
                        Text("Contact")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                HStack {
                    Spacer()
                    Text("Hymo \(appVersion)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 320)
        .background(SettingsWindowConfigurator())
    }
}
