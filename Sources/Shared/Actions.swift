import Foundation
import Darwin

enum MenuAction: String, Codable, CaseIterable {
    // Preserve the wire value for requests from an extension loaded before an upgrade.
    case openTerminal = "openOtty"
    case copyPath, createTXT, createMD
}

enum ContextKind: String, Codable { case items, container }

struct FinderContext: Codable {
    let kind: ContextKind
    let target: String?
    let selection: [String]

    var paths: [String] {
        if kind == .items, !selection.isEmpty { return selection }
        return target.map { [$0] } ?? []
    }

    func directory() throws -> URL {
        guard paths.count == 1, let path = paths.first else {
            throw ActionError.message("请右键单个文件、文件夹，或文件夹内的空白处。")
        }
        let url = try validatedFileURL(path)
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        if values.isDirectory == true, values.isPackage != true { return url }
        return url.deletingLastPathComponent()
    }
}

enum ActionError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

func validatedFileURL(_ path: String) throws -> URL {
    guard path.hasPrefix("/"), !path.utf8.contains(0) else {
        throw ActionError.message("无法识别文件路径。请在 Finder 的普通文件夹中重试。")
    }
    return URL(fileURLWithPath: path)
}

struct ActionRequest: Codable {
    static let scheme = "mouseextension"
    let action: MenuAction
    let context: FinderContext

    func url() throws -> URL {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        parts.host = "perform"
        parts.queryItems = [URLQueryItem(name: "request", value: try JSONEncoder().encode(self).base64EncodedString())]
        guard let url = parts.url else { throw ActionError.message("无法生成操作请求。") }
        return url
    }

    static func decode(_ url: URL) throws -> Self {
        guard url.absoluteString.utf8.count <= 1_048_576,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == scheme, parts.host == "perform",
              parts.path.isEmpty, parts.user == nil, parts.password == nil,
              parts.port == nil, parts.fragment == nil,
              parts.queryItems?.count == 1,
              let item = parts.queryItems?.first, item.name == "request",
              let value = item.value, let data = Data(base64Encoded: value)
        else { throw ActionError.message("无效的右键操作请求。") }
        let request = try JSONDecoder().decode(Self.self, from: data)
        guard !request.context.paths.isEmpty, request.context.selection.count <= 10_000 else {
            throw ActionError.message("没有可操作的路径。")
        }
        for path in request.context.paths { _ = try validatedFileURL(path) }
        return request
    }
}

enum FileCreator {
    /// O_EXCL also rejects an existing symlink. Concurrent clicks never truncate files.
    static func create(in directory: URL, extension suffix: String) throws -> URL {
        guard ["txt", "md"].contains(suffix) else { throw ActionError.message("不支持的文件类型。") }
        let directoryFD = Darwin.open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard directoryFD >= 0 else { throw posixError(directory) }
        defer { Darwin.close(directoryFD) }
        for index in 0..<10_000 {
            let name = "未命名" + (index == 0 ? "" : " \(index + 1)") + ".\(suffix)"
            let url = directory.appendingPathComponent(name)
            let fd = name.withCString { Darwin.openat(directoryFD, $0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o644)) }
            if fd >= 0 { Darwin.close(fd); return url }
            if errno != EEXIST { throw posixError(url) }
        }
        throw ActionError.message("同名文件过多，请先整理当前文件夹。")
    }

    private static func posixError(_ url: URL) -> Error {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
}
