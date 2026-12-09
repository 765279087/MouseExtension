import AppKit
import FinderSync
import OSLog

@objc(MouseFinderSync)
final class MouseFinderSync: FIFinderSync {
    private let logger = Logger(subsystem: "local.mouseextension.finder", category: "menu")
    private var nextRequestID = 1
    private var requests: [Int: URL] = [:]

    override init() {
        super.init()
        updateRoots()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateRoots), name: NSWorkspace.didMountNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateRoots), name: NSWorkspace.didUnmountNotification, object: nil)
        logger.info("Finder extension started")
    }

    @objc private func updateRoots() {
        // Root covers local folders; explicit volume roots cover external / network mounts.
        var roots: Set<URL> = [URL(fileURLWithPath: "/", isDirectory: true)]
        roots.formUnion(FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? [])
        FIFinderSyncController.default().directoryURLs = roots
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        let kind: ContextKind = menuKind == .contextualMenuForContainer ? .container : .items
        let context = FinderContext(kind: kind, target: controller.targetedURL()?.path,
                                    selection: controller.selectedItemURLs()?.map(\.path) ?? [])
        guard !context.paths.isEmpty else { return nil }
        let menu = NSMenu(title: "MouseExtension")
        menu.autoenablesItems = false
        menu.addItem(.separator())
        add("在终端中打开", symbol: "terminal", action: .openTerminal, context: context, to: menu)
        add(context.paths.count > 1 ? "复制所选路径" : "复制当前路径", symbol: "doc.on.doc", action: .copyPath, context: context, to: menu)
        let create = NSMenuItem(title: "新建文件", action: nil, keyEquivalent: "")
        create.image = menuSymbol("doc.badge.plus")
        create.isEnabled = context.paths.count == 1
        let submenu = NSMenu(title: "新建文件")
        submenu.autoenablesItems = false
        add("文本文档 (.txt)", symbol: "doc.text", action: .createTXT, context: context, to: submenu)
        add("Markdown (.md)", symbol: "text.alignleft", action: .createMD, context: context, to: submenu)
        create.submenu = submenu
        menu.addItem(create)
        menu.addItem(.separator())
        return menu
    }

    private func add(_ title: String, symbol: String, action: MenuAction, context: FinderContext, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: #selector(performAction(_:)), keyEquivalent: "")
        item.target = self
        item.image = menuSymbol(symbol)
        // Freeze the right-click context; Finder selection can change before delivery.
        // Finder proxies menu items across processes; representedObject is not preserved.
        // Integer tags survive this boundary. Retain a bounded set of frozen requests.
        item.tag = nextRequestID
        nextRequestID += 1
        requests[item.tag] = try? ActionRequest(action: action, context: context).url()
        requests.removeValue(forKey: item.tag - 256)
        item.isEnabled = requests[item.tag] != nil && (action == .copyPath || context.paths.count == 1)
        menu.addItem(item)
    }

    private func menuSymbol(_ name: String) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        // Finder Sync transports images as pixels and does not reliably preserve template
        // tinting. Resolve Apple's semantic label color for EACH newly opened menu, then
        // send a raster of the original SF Symbol. Never cache a light/dark colored icon.
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size)
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            image.lockFocus()
            let ratio = min(size.width / symbol.size.width, size.height / symbol.size.height)
            let drawnSize = NSSize(width: symbol.size.width * ratio, height: symbol.size.height * ratio)
            symbol.draw(in: NSRect(x: (size.width - drawnSize.width) / 2,
                                  y: (size.height - drawnSize.height) / 2,
                                  width: drawnSize.width, height: drawnSize.height))
            NSColor.labelColor.setFill()
            NSRect(origin: .zero, size: size).fill(using: .sourceIn)
            image.unlockFocus()
        }
        image.isTemplate = false
        return image
    }

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let url = requests[sender.tag] else {
            logger.error("Missing menu request for tag \(sender.tag)")
            return
        }
        // The extension stays sandboxed and light. The containing app does file I/O.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open(url, configuration: configuration) { [logger] _, error in
            if let error { logger.error("Cannot deliver action: \(error.localizedDescription, privacy: .public)") }
        }
    }
}
