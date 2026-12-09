import Foundation
import Darwin

@main
enum CoreTests {
    static var checks = 0
    static func expect(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
        checks += 1
        guard try condition() else { throw ActionError.message("FAIL: \(label)") }
    }

    static func rejects(_ label: String, _ block: () throws -> Void) throws {
        var rejected = false
        do { try block() } catch { rejected = true }
        try expect(rejected, label)
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MouseExtensionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let unusual = root.appendingPathComponent("中文 空格 ' \" $() & # % +\n目录", isDirectory: true)
        try FileManager.default.createDirectory(at: unusual, withIntermediateDirectories: true)
        let first = try FileCreator.create(in: unusual, extension: "txt")
        try expect(first.lastPathComponent == "未命名.txt", "default TXT name")
        try Data("preserve me".utf8).write(to: first)
        let second = try FileCreator.create(in: unusual, extension: "txt")
        try expect(second.lastPathComponent == "未命名 2.txt", "collision increments")
        try expect(String(contentsOf: first, encoding: .utf8) == "preserve me", "existing data preserved")
        let markdown = try FileCreator.create(in: unusual, extension: "md")
        try expect(markdown.pathExtension == "md" && Data(contentsOf: markdown).isEmpty, "empty Markdown")
        let symlink = unusual.appendingPathComponent("未命名 3.txt")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: first)
        let next = try FileCreator.create(in: unusual, extension: "txt")
        try expect(next.lastPathComponent == "未命名 4.txt", "existing symlink skipped")
        try expect(String(contentsOf: first, encoding: .utf8) == "preserve me", "symlink target preserved")
        let stale = FinderContext(kind: .container, target: unusual.path, selection: [first.path])
        try expect(stale.paths == [unusual.path], "background ignores stale selection")
        try expect(stale.directory() == unusual, "background directory")
        let fileContext = FinderContext(kind: .items, target: unusual.path, selection: [first.path])
        try expect(fileContext.directory() == unusual, "selected file uses parent")
        let folderContext = FinderContext(kind: .items, target: root.path, selection: [unusual.path])
        try expect(folderContext.directory() == unusual, "selected folder uses itself")
        let multi = FinderContext(kind: .items, target: unusual.path, selection: [first.path, second.path])
        try expect(multi.paths == [first.path, second.path], "copy preserves multiple paths")
        try rejects("ambiguous multi-selection rejects create/open") { _ = try multi.directory() }
        for action in MenuAction.allCases {
            let request = ActionRequest(action: action, context: folderContext)
            let decoded = try ActionRequest.decode(request.url())
            try expect(decoded.action == action && decoded.context.paths == [unusual.path], "URL roundtrip \(action)")
        }
        let appPackage = root.appendingPathComponent("Fake.app", isDirectory: true)
        try FileManager.default.createDirectory(at: appPackage, withIntermediateDirectories: true)
        try expect(FinderContext(kind: .items, target: nil, selection: [appPackage.path]).directory() == root, "package uses containing folder")
        try rejects("relative path rejected") { _ = try validatedFileURL("../a") }
        try rejects("null byte rejected") { _ = try validatedFileURL("/tmp/a\0b") }
        try rejects("invalid request rejected") { _ = try ActionRequest.decode(URL(string: "mouseextension://perform?request=invalid")!) }
        try rejects("unknown action rejected") {
            let raw = Data(#"{"action":"execute","context":{"kind":"container","target":"/tmp","selection":[]}}"#.utf8).base64EncodedString()
            var parts = URLComponents(string: "mouseextension://perform")!
            parts.queryItems = [URLQueryItem(name: "request", value: raw)]
            _ = try ActionRequest.decode(parts.url!)
        }
        try rejects("no selection rejected") {
            _ = try ActionRequest.decode(ActionRequest(action: .copyPath, context: FinderContext(kind: .items, target: nil, selection: [])).url())
        }
        try rejects("unsupported suffix rejected") { _ = try FileCreator.create(in: root, extension: "command") }
        try rejects("missing directory rejected") { _ = try FileCreator.create(in: root.appendingPathComponent("missing"), extension: "txt") }
        try rejects("file as directory rejected") { _ = try FileCreator.create(in: first, extension: "txt") }
        // A read-only pseudo filesystem must report failure rather than report a created file.
        try rejects("read-only system directory rejected") { _ = try FileCreator.create(in: URL(fileURLWithPath: "/System"), extension: "txt") }

        let parallel = root.appendingPathComponent("parallel", isDirectory: true)
        try FileManager.default.createDirectory(at: parallel, withIntermediateDirectories: true)
        let lock = NSLock()
        var files: [URL] = []
        var errors: [Error] = []
        DispatchQueue.concurrentPerform(iterations: 32) { _ in
            do {
                let file = try FileCreator.create(in: parallel, extension: "txt")
                lock.lock(); files.append(file); lock.unlock()
            } catch { lock.lock(); errors.append(error); lock.unlock() }
        }
        try expect(errors.isEmpty && Set(files).count == 32, "32 concurrent creations are unique")
        try expect(FileManager.default.contentsOfDirectory(atPath: parallel.path).count == 32, "all concurrent files exist")
        print("PASS: \(checks) checks (paths, context, URL protocol, atomic creation, concurrency, errors)")
    }
}
