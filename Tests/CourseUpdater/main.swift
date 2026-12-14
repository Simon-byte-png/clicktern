import Foundation

var failures = 0
func check(_ cond: Bool, _ name: String) {
    if cond { print("PASS \(name)") }
    else { print("FAIL \(name)"); failures += 1 }
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let fm = FileManager.default
let tmp = fm.temporaryDirectory.appendingPathComponent("clicktern-updater-test-\(UUID().uuidString)", isDirectory: true)
try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmp) }

let bundledDir = tmp.appendingPathComponent("bundled", isDirectory: true)
let verifiedDir = tmp.appendingPathComponent("verified", isDirectory: true)
try fm.createDirectory(at: bundledDir, withIntermediateDirectories: true)

let sampleURL = root.appendingPathComponent("CourseLab/workbuddy/explore/workbuddy-basics.json")
let originalData = try Data(contentsOf: sampleURL)
let originalPack = try JSONDecoder().decode(TutorialPack.self, from: originalData)
try originalData.write(to: bundledDir.appendingPathComponent("workbuddy-basics.json"))

// Build an updated rev+1 valid JSON by bumping revision and title in raw JSON
var jsonObj = try JSONSerialization.jsonObject(with: originalData) as! [String: Any]
let nextRev = originalPack.revision + 1
jsonObj["revision"] = nextRev
jsonObj["title"] = "第一课 · 用好聊天框（热更新版）"
let updatedData = try JSONSerialization.data(withJSONObject: jsonObj, options: [.sortedKeys])
let updatedHash = CourseUpdater.sha256Hex(updatedData)

func makeManifest(file: String = "workbuddy-basics.json", revision: Int = nextRev, hash: String = updatedHash) -> Data {
    let m = CourseManifest(
        version: "0.6.1",
        updatedAt: "2026-12-13",
        courses: [.init(id: originalPack.id, revision: revision, file: file, sha256: hash)]
    )
    return try! JSONEncoder().encode(m)
}

// 1. Untrusted origin rejected
let badOrigin = CourseUpdater.apply(
    manifestURL: URL(string: "https://evil.example.com/courses/manifest.json")!,
    verifiedDirectory: verifiedDir,
    existingPacks: [originalPack.id: originalPack],
    existingFileData: { _ in originalData },
    fetch: { _ in makeManifest() }
)
if case .failed = badOrigin { check(true, "untrusted update host is rejected") }
else { check(false, "untrusted update host is rejected") }

// 2. Path traversal filename rejected
let traversal = CourseUpdater.apply(
    verifiedDirectory: verifiedDir,
    existingPacks: [originalPack.id: originalPack],
    existingFileData: { _ in originalData },
    fetch: { url in
        if url.lastPathComponent == "manifest.json" { return makeManifest(file: "../evil.json") }
        return updatedData
    }
)
if case .failed = traversal { check(true, "path traversal filename is rejected") }
else { check(false, "path traversal filename is rejected") }

// 3. SHA-256 mismatch rejected without writing to disk
let badHash = CourseUpdater.apply(
    verifiedDirectory: verifiedDir,
    existingPacks: [originalPack.id: originalPack],
    existingFileData: { _ in originalData },
    fetch: { url in
        if url.lastPathComponent == "manifest.json" {
            return makeManifest(hash: String(repeating: "0", count: 64))
        }
        return updatedData
    }
)
if case .failed = badHash, !fm.fileExists(atPath: verifiedDir.appendingPathComponent("workbuddy-basics.json").path) {
    check(true, "mismatched sha256 is rejected without modifying disk")
} else {
    check(false, "mismatched sha256 is rejected without modifying disk")
}

// 4. Valid newer revision updates VerifiedCourses and overrides bundled copy even when allowLocal == false
let applied = CourseUpdater.apply(
    verifiedDirectory: verifiedDir,
    existingPacks: [originalPack.id: originalPack],
    existingFileData: { _ in originalData },
    fetch: { url in
        if url.lastPathComponent == "manifest.json" { return makeManifest() }
        return updatedData
    }
)
check(applied == .updated(count: 1, total: 1), "valid course update writes to verified directory")

let loaded = TutorialLibrary.load(bundledDirectory: bundledDir, verifiedDirectory: verifiedDir, localDirectory: nil, allowLocal: false)
check(loaded.count == 1 && loaded[0].revision == nextRev && loaded[0].title.contains("热更新版"),
      "TutorialLibrary loads verified update over bundled copy with allowLocal=false")

// 5. Same revision & same hash reports upToDate without redownloading course file
var fetchedCourse = false
let upToDate = CourseUpdater.apply(
    verifiedDirectory: verifiedDir,
    existingPacks: [loaded[0].id: loaded[0]],
    existingFileData: { _ in updatedData },
    fetch: { url in
        if url.lastPathComponent == "manifest.json" { return makeManifest() }
        fetchedCourse = true
        return updatedData
    }
)
check(upToDate == .upToDate(total: 1) && !fetchedCourse, "unchanged course skips redownload and reports upToDate")

// 6. Downgrade revision is ignored
let downgrade = CourseUpdater.apply(
    verifiedDirectory: verifiedDir,
    existingPacks: [loaded[0].id: loaded[0]],
    existingFileData: { _ in updatedData },
    fetch: { url in
        if url.lastPathComponent == "manifest.json" {
            return makeManifest(revision: originalPack.revision, hash: CourseUpdater.sha256Hex(originalData))
        }
        return originalData
    }
)
check(downgrade == .upToDate(total: 1), "older manifest revision cannot downgrade verified course")

print("\(failures) failures")
if failures > 0 { exit(1) }
