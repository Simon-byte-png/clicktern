import AppKit
import ApplicationServices
import Security

/// Customer-facing setup information, with no conversation or account identifier.
struct ProductInfo: Codable {
    var productName: String
    var version: String
    var build: String
    var publisher: String
    var supportURL: String
    var testedWorkBuddyVersions: [String]
    var channel: String
    var courseIDs: [String]? = nil
    var pilotWorkBuddyVersions: [String]? = nil

    static let firstCourseID = "workbuddy-first-task"

    enum VersionRecord: String {
        case tested = "有验收记录"
        case pilot = "有社区验证记录"
        case unlisted = "尚无预先验收记录"
    }

    func record(for version: String) -> VersionRecord {
        if testedWorkBuddyVersions.contains(version) { return .tested }
        if channel == "pilot", pilotWorkBuddyVersions?.contains(version) == true { return .pilot }
        return .unlisted
    }

    func homeCourseIDs(available: [String]) -> [String] {
        let first = Self.firstCourseID
        if channel == "development" {
            return ([first] + available.filter { $0 != first }).filter(available.contains)
        }
        if channel == "pilot" {
            var seen = Set<String>()
            return (courseIDs ?? []).filter { available.contains($0) && seen.insert($0).inserted }
        }
        return available.contains(first) ? [first] : []
    }
    static let current: ProductInfo = {
        guard let url=Bundle.main.url(forResource:"Product",withExtension:"json"),
              let data=try? Data(contentsOf:url),let info=try? JSONDecoder().decode(ProductInfo.self,from:data) else {
            return .init(productName:"Clicktern · WorkBuddy 实操课",version:"1.0.0",build:"16",publisher:"",supportURL:"",testedWorkBuddyVersions:["5.11.3","5.13.1"],channel:"candidate")
        }
        return info
    }()
}

struct SetupState: Equatable {
    static let workBuddyID = "com.tencent.workbuddy.mac"
    static let preferredPathKey = "preferredWorkBuddyApp"
    var workBuddyURL: URL?
    struct Release: Equatable {
        let version: String
        let build: String?
    }
    var release: Release?
    var workBuddyVersion: String? { release?.version }
    var needsInstallation: Bool
    var workBuddyOnInstallImage = false

    // This gate permits opening the official app. The live course checks its own
    // window, controls and step evidence before enabling observed progress.
    var canStart: Bool { release != nil && workBuddyURL != nil && !needsInstallation && !workBuddyOnInstallImage }

    var matchesInstalledRelease: Bool {
        guard let release, let url = workBuddyURL else { return false }
        return Self.readRelease(at: url) == release
    }

    var message: String {
        if needsInstallation { return "请先把 Clicktern 拖到“应用程序”，再打开。" }
        if workBuddyOnInstallImage { return "请把 WorkBuddy 从安装镜像拖到“应用程序”，再点重新检查。" }
        guard let version = workBuddyVersion else { return "尚未找到 WorkBuddy。已安装的话，可以手动选择应用。" }
        return "已找到 WorkBuddy \(version)。"
    }

    static func normalized(_ url: URL) -> URL { url.standardizedFileURL.resolvingSymlinksInPath() }

    private static func onInstallImage(_ url: URL) -> Bool {
        url.pathComponents.contains("AppTranslocation") ||
            (url.path.hasPrefix("/Volumes/") && (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true)
    }

    // Match the signing team and identifier of the installed Tencent binary.
    // macOS validates the application executable and signature; the lesson never
    // opens course-supplied application paths or reads another app's controls.
    private static let officialRequirement: SecRequirement? = {
        var requirement: SecRequirement?
        let rule = #"identifier "com.tencent.workbuddy.mac" and anchor apple generic and certificate leaf[subject.OU] = FN2V63AD2J"#
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }()

    static func isOfficialApp(_ url: URL) -> Bool {
        var code: SecStaticCode?
        guard let requirement = officialRequirement,
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), requirement) == errSecSuccess
    }

    static func isOfficialProcess(_ pid: pid_t) -> Bool {
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        var guest: SecCode?
        guard let requirement = officialRequirement,
              SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest else { return false }
        return SecCodeCheckValidity(guest, [], requirement) == errSecSuccess
    }

    static func readRelease(at url: URL) -> Release? {
        // Bundle.infoDictionary may still describe the previous installation.
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == workBuddyID,
              let version = info["CFBundleShortVersionString"] as? String, !version.isEmpty else { return nil }
        return Release(version: version, build: info["CFBundleVersion"] as? String)
    }

    static func inspect(candidates: [URL], coachURL: URL = Bundle.main.bundleURL,
                        verify: (URL) -> Bool = isOfficialApp) -> SetupState {
        var result = SetupState(needsInstallation: onInstallImage(normalized(coachURL)))
        var seen = Set<String>()
        for candidate in candidates {
            let url = normalized(candidate)
            guard seen.insert(url.path).inserted, url.pathExtension.lowercased() == "app",
                  !url.pathComponents.contains(".Trash"), !url.pathComponents.contains(".Trashes") else { continue }
            guard let release = readRelease(at: url), verify(url) else { continue }
            if onInstallImage(url) {
                result.workBuddyOnInstallImage = true
                continue
            }
            result.workBuddyURL = url
            result.release = release
            result.workBuddyOnInstallImage = false
            break
        }
        return result
    }

    static func inspect() -> SetupState {
        let preferred = UserDefaults.standard.string(forKey: preferredPathKey).map { URL(fileURLWithPath: $0) }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: workBuddyID).compactMap(\.bundleURL)
        let folders = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask)
            + FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask)
        let candidates = [preferred].compactMap { $0 } + running + folders.map { $0.appendingPathComponent("WorkBuddy.app") }
        let result = inspect(candidates: candidates)
        if result.workBuddyURL != nil { return result }
        let registered = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: workBuddyID)
        let fallback = inspect(candidates: registered)
        return fallback.workBuddyURL != nil || !result.workBuddyOnInstallImage ? fallback : result
    }

    var runningWorkBuddy: NSRunningApplication? {
        guard let workBuddyURL else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: Self.workBuddyID).first {
            !$0.isTerminated && $0.bundleURL.map(Self.normalized)?.path == workBuddyURL.path
                && Self.isOfficialProcess($0.processIdentifier)
        }
    }
}
