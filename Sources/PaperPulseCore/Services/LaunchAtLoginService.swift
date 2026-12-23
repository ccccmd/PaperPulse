import Foundation
#if canImport(ServiceManagement)
import ServiceManagement
#endif

public enum LaunchAtLoginError: LocalizedError, Equatable, Sendable {
    case unableToResolveAppPath
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unableToResolveAppPath:
            return "未能解析当前应用包路径，请从 PaperPulse.app 启动后再开启"
        case .writeFailed(let detail):
            return "配置开机自启动失败：\(detail)"
        }
    }
}

/// macOS 用户级开机登录自启动管理器（基于 `~/Library/LaunchAgents/com.ned.paperpulse.launchatlogin.plist`，兼容 Ad-hoc 签名与任意安装目录，并在应用移动位置后自动自愈更新路径）
public struct LaunchAtLoginService: Sendable {
    public static let agentLabel = "com.ned.paperpulse.launchatlogin"
    public static let plistFileName = "com.ned.paperpulse.launchatlogin.plist"
    public static let launchedAtLoginArg = "--launched-at-login"

    public let launchAgentsDirectory: URL
    private let targetPathResolver: @Sendable () -> String?
    private let isSystemDefaultDirectory: Bool

    public init(
        launchAgentsDirectory: URL? = nil,
        targetPathResolver: (@Sendable () -> String?)? = nil
    ) {
        if let customDir = launchAgentsDirectory {
            self.launchAgentsDirectory = customDir
            self.isSystemDefaultDirectory = false
        } else {
            self.launchAgentsDirectory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            self.isSystemDefaultDirectory = true
        }
        self.targetPathResolver = targetPathResolver ?? { Self.resolveDefaultAppOrExecutablePath() }
    }

    public var plistURL: URL {
        launchAgentsDirectory.appendingPathComponent(Self.plistFileName, isDirectory: false)
    }

    /// 解析当前运行的 `.app` 包路径（优先定位外层 `.app`，同时自动拦截测试运行器避免误注册）
    public static func resolveDefaultAppOrExecutablePath(
        bundleURL: URL = Bundle.main.bundleURL,
        executableURL: URL? = Bundle.main.executableURL
    ) -> String? {
        if bundleURL.pathExtension.lowercased() == "app" {
            return bundleURL.path
        }
        if let execURL = executableURL {
            let execName = execURL.deletingPathExtension().lastPathComponent.lowercased()
            if execName.contains("testrunner") || execName == "xctest" || execName == "swift-test" {
                return nil
            }
            var cursor = execURL.deletingLastPathComponent()
            for _ in 0..<4 {
                if cursor.pathExtension.lowercased() == "app" {
                    return cursor.path
                }
                let parent = cursor.deletingLastPathComponent()
                if parent.path == cursor.path { break }
                cursor = parent
            }
            return execURL.path
        }
        return nil
    }

    public static func buildProgramArguments(forTargetPath targetPath: String) -> [String] {
        let trimmed = targetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasSuffix(".app") {
            return ["/usr/bin/open", "-a", trimmed, "--args", launchedAtLoginArg]
        }
        return [trimmed, launchedAtLoginArg]
    }

    public static func extractTargetPath(fromProgramArguments args: [String]) -> String? {
        guard !args.isEmpty else { return nil }
        if args.count >= 3 && args[0] == "/usr/bin/open" && args[1] == "-a" {
            return args[2]
        }
        return args[0]
    }

    public func isCurrentlyRegistered() -> Bool {
        guard let dict = loadPlistDictionary(),
              let runAtLoad = dict["RunAtLoad"] as? Bool else {
            return false
        }
        return runAtLoad
    }

    public func registeredTargetPath() -> String? {
        guard let dict = loadPlistDictionary(),
              let args = dict["ProgramArguments"] as? [String] else {
            return nil
        }
        return Self.extractTargetPath(fromProgramArguments: args)
    }

    public func setEnabled(_ enabled: Bool) throws {
        if enabled {
            guard let rawPath = targetPathResolver()?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawPath.isEmpty else {
                throw LaunchAtLoginError.unableToResolveAppPath
            }

            let plistDict: [String: Any] = [
                "Label": Self.agentLabel,
                "LimitLoadToSessionType": "Aqua",
                "ProcessType": "Interactive",
                "ProgramArguments": Self.buildProgramArguments(forTargetPath: rawPath),
                "RunAtLoad": true,
                "KeepAlive": false
            ]

            do {
                try FileManager.default.createDirectory(
                    at: launchAgentsDirectory,
                    withIntermediateDirectories: true
                )
                let xmlData = try PropertyListSerialization.data(
                    fromPropertyList: plistDict,
                    format: .xml,
                    options: 0
                )
                try xmlData.write(to: plistURL, options: .atomic)
            } catch {
                throw LaunchAtLoginError.writeFailed(error.localizedDescription)
            }
        } else {
            if FileManager.default.fileExists(atPath: plistURL.path) {
                do {
                    try FileManager.default.removeItem(at: plistURL)
                } catch {
                    throw LaunchAtLoginError.writeFailed(error.localizedDescription)
                }
            }
            if isSystemDefaultDirectory {
                #if canImport(ServiceManagement)
                if #available(macOS 13.0, *), SMAppService.mainApp.status == .enabled {
                    try? SMAppService.mainApp.unregister()
                }
                #endif
            }
        }
    }

    /// 正常启动时对已开启的自启动项执行路径自愈（例如用户将 `PaperPulse.app` 从下载目录移入 `/Applications` 后自动刷新 plist 目标路径）
    @discardableResult
    public func reconcileOnStartup(preferenceEnabled: Bool) -> Bool {
        guard preferenceEnabled else { return true }
        guard let currentPath = targetPathResolver()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !currentPath.isEmpty else {
            return false
        }
        if !isCurrentlyRegistered() || registeredTargetPath() != currentPath {
            do {
                try setEnabled(true)
                return true
            } catch {
                return false
            }
        }
        return true
    }

    private func loadPlistDictionary() -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: plistURL.path),
              let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else {
            return nil
        }
        return dict
    }
}
