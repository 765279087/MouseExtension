import AppKit
import SwiftUI
import Combine
import FinderSync
import OSLog
import ServiceManagement

enum ProcessRunner {
    static func run(_ executable: URL, _ arguments: [String], completion: @escaping (Result<String, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let output = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = output
            process.standardError = output
            do {
                try process.run()
                let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: timeout)
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                timeout.cancel()
                let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let result: Result<String, Error> = process.terminationStatus == 0 ? .success(message) : .failure(ActionError.message(message.isEmpty ? "操作未完成（退出码 \(process.terminationStatus)）。" : message))
                DispatchQueue.main.async { completion(result) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }
}

final class AppModel: ObservableObject {
    @Published var extensionEnabled = false
    @Published var installedTerminals: Set<TerminalApplication> = []
    @Published var selectedTerminal = TerminalApplication.saved() {
        didSet { UserDefaults.standard.set(selectedTerminal.rawValue, forKey: TerminalApplication.preferenceKey) }
    }
    @Published var feedback = "准备就绪。请在 Finder 中右键文件或文件夹。"
    @Published var repairing = false
    @Published var selectedFolder: URL?
    @Published var loginStatus: SMAppService.Status = .notRegistered
    private let logger = Logger(subsystem: "local.mouseextension", category: "actions")

    func refresh() {
        extensionEnabled = FIFinderSyncController.isExtensionEnabled
        installedTerminals = Set(TerminalApplication.allCases.filter { $0.applicationURL != nil })
        loginStatus = SMAppService.mainApp.status
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            let service = SMAppService.mainApp
            if enabled {
                if service.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                } else if service.status != .enabled {
                    try service.register()
                }
            } else if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
            refresh()
            switch loginStatus {
            case .enabled: feedback = "已开启登录时自动运行。登录后仅显示菜单栏图标。"
            case .requiresApproval: feedback = "请在系统设置的“登录项”中允许 MouseExtension 自动运行。"
            case .notRegistered: feedback = "已关闭登录时自动运行。"
            case .notFound: feedback = "无法找到登录项，请确认 App 已安装到应用程序文件夹。"
            @unknown default: feedback = "请在系统设置中检查登录项状态。"
            }
        } catch { refresh(); report(error) }
    }

    func perform(_ request: ActionRequest) {
        do {
            switch request.action {
            case .copyPath:
                let paths = request.context.paths
                guard !paths.isEmpty else { throw ActionError.message("没有可复制的路径。") }
                for path in paths { _ = try validatedFileURL(path) }
                NSPasteboard.general.clearContents()
                guard NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string) else {
                    throw ActionError.message("剪贴板暂时不可用，请重试。")
                }
                feedback = paths.count > 1 ? "已复制 \(paths.count) 个路径。" : "已复制：\(paths[0])"
            case .createTXT, .createMD:
                let directory = try request.context.directory()
                let file = try FileCreator.create(in: directory, extension: request.action == .createTXT ? "txt" : "md")
                feedback = "已创建：\(file.lastPathComponent) · 按 Return 可在 Finder 中重命名。"
                NSWorkspace.shared.activateFileViewerSelecting([file])
            case .openTerminal:
                let directory = try request.context.directory()
                let terminal = selectedTerminal
                guard let app = terminal.applicationURL else {
                    throw ActionError.message("未找到 \(terminal.title)。请在 MouseExtension 中选择已安装的终端。")
                }
                let finished: (Result<String, Error>) -> Void = { [weak self] result in
                    switch result {
                    case .success: self?.feedback = "已在 \(terminal.title) 中打开：\(directory.path)"
                    case .failure(let error): self?.report(error)
                    }
                }
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                let opened: (NSRunningApplication?, Error?) -> Void = { _, error in
                    DispatchQueue.main.async {
                        if let error { finished(.failure(error)) }
                        else { finished(.success("")) }
                    }
                }
                if terminal == .otty {
                    let cli = app.appendingPathComponent("Contents/MacOS/otty-cli")
                    guard FileManager.default.isExecutableFile(atPath: cli.path) else {
                        throw ActionError.message("此版本的 Otty 缺少 otty-cli，请更新 Otty 或选择其他终端。")
                    }
                    // Otty handles a folder document as a browser pane; its CLI opens a shell.
                    ProcessRunner.run(cli, ["open", directory.path]) { result in
                        switch result {
                        case .success:
                            NSWorkspace.shared.openApplication(at: app, configuration: config, completionHandler: opened)
                        case .failure:
                            finished(result)
                        }
                    }
                } else {
                    // Terminal and iTerm support folder documents. Pass a URL, never shell text.
                    NSWorkspace.shared.open([directory], withApplicationAt: app, configuration: config, completionHandler: opened)
                }
            }
        } catch { report(error) }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择文件夹"
        panel.begin { [weak self] response in
            if response == .OK { self?.selectedFolder = panel.url }
        }
    }

    func performInChosenFolder(_ action: MenuAction) {
        guard let folder = selectedFolder else { return }
        perform(ActionRequest(action: action, context: FinderContext(kind: .container, target: folder.path, selection: [])))
    }

    func repair() {
        guard !repairing, let plugins = Bundle.main.builtInPlugInsURL else { return }
        repairing = true
        let extensionURL = plugins.appendingPathComponent("MouseExtensionFinder.appex")
        feedback = "正在重新注册 Finder 扩展…"
        ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/pluginkit"), ["-a", extensionURL.path]) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.repairing = false
                self.report(error)
            case .success:
                ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/pluginkit"), ["-e", "use", "-i", "local.mouseextension.finder"]) { [weak self] result in
                    guard let self else { return }
                    self.repairing = false
                    self.refresh()
                    if case .failure(let error) = result { self.report(error); return }
                    self.feedback = "已重新注册。若菜单仍未出现，请在系统设置中关闭再开启 MouseExtension Finder。"
                }
            }
        }
    }

    func report(_ error: Error) {
        feedback = error.localizedDescription
        logger.error("Action failed: \(error.localizedDescription, privacy: .public)")
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "操作未完成"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "cursorarrow.click.2").font(.system(size: 34)).foregroundStyle(.blue)
                    .frame(width: 64, height: 64).background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 4) {
                    Text("MouseExtension").font(.system(size: 25, weight: .semibold))
                    Text("Finder 右键，刚好够用。").foregroundStyle(.secondary)
                }
                Spacer()
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(model.extensionEnabled ? "Finder 扩展已启用" : "需要启用 Finder 扩展", systemImage: model.extensionEnabled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(model.extensionEnabled ? .green : .orange)
                    Spacer()
                    Button("打开扩展设置") { FIFinderSyncController.showExtensionManagementInterface() }
                }
                Text("首次使用：在系统设置的 Finder 扩展列表中开启 MouseExtension Finder。开启后，在普通文件夹中右键即可使用。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Picker("打开终端使用", selection: $model.selectedTerminal) {
                        ForEach(TerminalApplication.allCases) { terminal in
                            Text(terminal.title + (model.installedTerminals.contains(terminal) ? "" : "（未安装）"))
                                .tag(terminal)
                                .disabled(!model.installedTerminals.contains(terminal))
                        }
                    }
                    Spacer()
                    Button(model.repairing ? "正在注册…" : "重新注册扩展") { model.repair() }.disabled(model.repairing)
                }
                Divider()
                Toggle("登录时自动运行", isOn: Binding(
                    get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
                if model.loginStatus == .requiresApproval {
                    HStack {
                        Text("等待系统授权").font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button("打开登录项设置") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
            }.padding(16).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 16) {
                feature("terminal", "在终端中打开", "使用上方选择的终端，进入右键所在目录。")
                feature("doc.on.doc", "复制当前路径", "复制完整路径；多选时每个路径占一行。")
                feature("doc.badge.plus", "快速新建文件", "TXT 或 Markdown；重名自动编号，创建后选中文件。")
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("快捷操作").font(.headline)
                    Spacer()
                    Button("选择文件夹…") { model.chooseFolder() }
                }
                Text(model.selectedFolder?.path ?? "也可以直接选择文件夹，在这里使用全部功能。")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                HStack {
                    Button("在终端中打开") { model.performInChosenFolder(.openTerminal) }
                    Button("复制路径") { model.performInChosenFolder(.copyPath) }
                    Button("新建 .txt") { model.performInChosenFolder(.createTXT) }
                    Button("新建 .md") { model.performInChosenFolder(.createMD) }
                }.disabled(model.selectedFolder == nil)
            }
            Text(model.feedback).font(.caption).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            Text("菜单不见了？先重新注册，再到扩展设置中关闭并重新开启。云盘、搜索结果等特殊位置可能由系统限制扩展菜单。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(28).frame(width: 560)
        .onAppear { model.refresh() }
        .onReceive(timer) { _ in model.refresh() }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 19)).foregroundStyle(.blue).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private var receivedAction = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launchedAtLogin = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "cursorarrow.click.2", accessibilityDescription: "MouseExtension")
        item.button?.image?.isTemplate = true
        let menu = NSMenu()
        menu.addItem(withTitle: "MouseExtension 设置…", action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Finder 扩展设置…", action: #selector(showExtensionSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 MouseExtension", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, !self.receivedAction, !launchedAtLogin else { return }
            self.showSettings()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        receivedAction = true
        for url in urls {
            do { model.perform(try ActionRequest.decode(url)) }
            catch { model.report(error) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    @objc func showSettings() {
        if window == nil {
            let controller = NSHostingController(rootView: SettingsView(model: model))
            let created = NSWindow(contentViewController: controller)
            created.title = "MouseExtension"
            created.styleMask = [.titled, .closable, .miniaturizable]
            created.isReleasedWhenClosed = false
            created.center()
            window = created
        }
        model.refresh()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func showExtensionSettings() { FIFinderSyncController.showExtensionManagementInterface() }

    // macOS Services provide an alternate selected-item entry if Finder Sync is unavailable.
    @objc func runService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        receivedAction = true
        guard let raw = userData, let action = MenuAction(rawValue: raw),
              let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { error.pointee = "未收到 Finder 文件路径。"; return }
        model.perform(ActionRequest(action: action, context: FinderContext(kind: .items, target: nil, selection: urls.map(\.path))))
    }
}

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
