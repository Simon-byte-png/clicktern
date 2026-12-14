import CryptoKit
import Foundation

struct CourseManifest: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let id: String
        let revision: Int
        let file: String
        let sha256: String
    }
    let version: String
    let updatedAt: String
    let courses: [Entry]
}

enum CourseUpdateResult: Equatable {
    case updated(count: Int, total: Int)
    case upToDate(total: Int)
    case failed(String)

    var message: String {
        switch self {
        case let .updated(count, _):
            return "已更新 \(count) 门课程，无需重装或重授权限。"
        case let .upToDate(total):
            return "当前已是最新课程（共 \(total) 门）。"
        case let .failed(reason):
            return reason
        }
    }
}

enum CourseUpdater {
    static let officialBaseURL = URL(string: "https://simon-byte-png.github.io/clicktern/courses/")!
    static let manifestURL = officialBaseURL.appendingPathComponent("manifest.json")
    static let maxCourseBytes = 200_000

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func isSafeFileName(_ name: String) -> Bool {
        !name.isEmpty && name.hasSuffix(".json") && !name.contains("/") && !name.contains("\\") && !name.contains("..")
    }

    static func isAllowedURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.absoluteString.hasPrefix(officialBaseURL.absoluteString)
    }

    /// Validate a downloaded course payload against its manifest entry and the current installed revision.
    static func validateCourse(data: Data, entry: CourseManifest.Entry, currentRevision: Int, currentData: Data? = nil) throws -> TutorialPack? {
        guard isSafeFileName(entry.file) else {
            throw NSError(domain: "CourseUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "课程文件名不受支持。"])
        }
        guard data.count > 0 && data.count < maxCourseBytes else {
            throw NSError(domain: "CourseUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "课程文件体积异常。"])
        }
        let actual = sha256Hex(data)
        guard actual.caseInsensitiveCompare(entry.sha256) == .orderedSame else {
            throw NSError(domain: "CourseUpdater", code: 3, userInfo: [NSLocalizedDescriptionKey: "课程校验值不匹配，已拒绝写入。"])
        }
        let pack = try JSONDecoder().decode(TutorialPack.self, from: data)
        try pack.validate()
        guard pack.id == entry.id, pack.revision == entry.revision else {
            throw NSError(domain: "CourseUpdater", code: 4, userInfo: [NSLocalizedDescriptionKey: "课程编号或修订号与清单不一致。"])
        }
        if entry.revision < currentRevision { return nil }
        if entry.revision == currentRevision, let currentData, sha256Hex(currentData) == actual {
            return nil
        }
        return pack
    }

    /// Apply a manifest using a pluggable fetcher (URLSession in production, stub in tests).
    static func apply(
        manifestURL: URL = manifestURL,
        verifiedDirectory: URL = TutorialLibrary.verifiedDirectory,
        existingPacks: [String: TutorialPack],
        existingFileData: (String) -> Data? = { id in
            let path = TutorialLibrary.verifiedDirectory.appendingPathComponent("\(id).json")
            if let data = try? Data(contentsOf: path) { return data }
            if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Courses/\(id).json"),
               let data = try? Data(contentsOf: bundled) { return data }
            return nil
        },
        fetch: (URL) throws -> Data
    ) -> CourseUpdateResult {
        guard isAllowedURL(manifestURL) else {
            return .failed("更新源地址不受信任，已取消更新。")
        }
        let manifestData: Data
        do {
            manifestData = try fetch(manifestURL)
        } catch {
            return .failed("暂时连不上课程更新源，可继续离线使用内置课程。")
        }
        guard manifestData.count > 0 && manifestData.count < maxCourseBytes,
              let manifest = try? JSONDecoder().decode(CourseManifest.self, from: manifestData),
              !manifest.courses.isEmpty else {
            return .failed("课程清单格式无效，保持当前课程不变。")
        }

        let base = manifestURL.deletingLastPathComponent()
        var updatedCount = 0
        var staged: [(id: String, data: Data)] = []

        for entry in manifest.courses {
            guard isSafeFileName(entry.file) else {
                return .failed("课程清单包含非法文件名，已取消更新。")
            }
            let currentRev = existingPacks[entry.id]?.revision ?? 0
            let currentData = existingFileData(entry.id)
            if entry.revision < currentRev { continue }
            if entry.revision == currentRev, let currentData,
               sha256Hex(currentData).caseInsensitiveCompare(entry.sha256) == .orderedSame {
                continue
            }
            let fileURL = base.appendingPathComponent(entry.file)
            guard isAllowedURL(fileURL) else {
                return .failed("课程下载地址不受信任，已取消更新。")
            }
            do {
                let data = try fetch(fileURL)
                if try validateCourse(data: data, entry: entry, currentRevision: currentRev, currentData: currentData) != nil {
                    staged.append((entry.id, data))
                }
            } catch {
                return .failed("课程 \(entry.id) 下载或校验失败，已保持原课程不变。")
            }
        }

        if !staged.isEmpty {
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: verifiedDirectory, withIntermediateDirectories: true)
                for item in staged {
                    let target = verifiedDirectory.appendingPathComponent("\(item.id).json")
                    let tmp = verifiedDirectory.appendingPathComponent(".\(item.id)-\(UUID().uuidString).tmp")
                    try item.data.write(to: tmp, options: .atomic)
                    if fm.fileExists(atPath: target.path) {
                        _ = try fm.replaceItemAt(target, withItemAt: tmp)
                    } else {
                        try fm.moveItem(at: tmp, to: target)
                    }
                    updatedCount += 1
                }
            } catch {
                return .failed("写入本地课程目录失败，已保持原课程不变。")
            }
        }

        let total = max(existingPacks.count, manifest.courses.count)
        return updatedCount > 0 ? .updated(count: updatedCount, total: total) : .upToDate(total: total)
    }

    static func fetchLive(_ url: URL) throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("Clicktern/\(ProductInfo.current.version)", forHTTPHeaderField: "User-Agent")
        let semaphore = DispatchSemaphore(value: 0)
        var receivedData: Data?
        var receivedError: Error?
        var statusCode = 0
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            receivedData = data
            receivedError = error
            statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 12) == .timedOut {
            task.cancel()
            throw NSError(domain: "CourseUpdater", code: 408, userInfo: [NSLocalizedDescriptionKey: "连接超时。"])
        }
        if let error = receivedError { throw error }
        guard (200..<300).contains(statusCode), let data = receivedData else {
            throw NSError(domain: "CourseUpdater", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "服务器返回异常状态（\(statusCode)）。"])
        }
        return data
    }
}
