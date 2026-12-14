import Foundation
var failures=0
func check(_ label:String,_ condition:Bool){if condition{print("PASS \(label)")}else{print("FAIL \(label)");failures += 1}}
func checkDiscovery() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let personal = root.appendingPathComponent("Home/Applications/WorkBuddy.app")
    let standard = root.appendingPathComponent("Applications/WorkBuddy.app")
    let renamed = root.appendingPathComponent("Tools/我的 WorkBuddy.app")
    let trash = root.appendingPathComponent(".Trash/WorkBuddy.app")
    func write(_ app: URL, version: String, build: String = "1", id: String = SetupState.workBuddyID) throws {
        let folder = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleVersion": build]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: folder.appendingPathComponent("Info.plist"), options: .atomic)
    }
    // Isolate discovery from Launch Services and use a controlled signer for these
    // synthetic bundles. The production signature check is exercised separately.
    func inspect(_ urls: [URL]) -> SetupState {
        SetupState.inspect(candidates: urls, coachURL: root, verify: { _ in true })
    }
    let missing = inspect([standard, personal])
    check("missing WorkBuddy prevents course start and offers manual selection", !missing.canStart && missing.message.contains("手动选择"))
    try write(personal,version:"5.11.3")
    var found = inspect([standard, personal])
    check("install in personal Applications after first inspection is immediately usable",
          found.canStart && found.workBuddyURL?.path == SetupState.normalized(personal).path)
    try write(personal,version:"5.99.0")
    found = inspect([standard,personal])
    check("unlisted version can open for a live interface check", found.canStart && found.workBuddyVersion == "5.99.0"
          && ProductInfo.current.record(for: "5.99.0") == .unlisted)
    let previous = found
    try write(personal, version: "5.99.0", build: "2")
    found = inspect([personal])
    check("same-version build update changes source identity without restarting Clicktern",
          previous != found && previous.release?.build == "1" && found.release?.build == "2")
    check("a scan begun before an in-place update cannot be used by an action",
          !previous.matchesInstalledRelease && found.matchesInstalledRelease)
    check("an update that fails the signature check cannot enter",
          !SetupState.inspect(candidates: [personal], coachURL: root, verify: { _ in false }).canStart)
    check("an unrelated running process cannot bind to this tutorial", !SetupState.isOfficialProcess(getpid()))
    try write(standard,version:"5.11.3",id:"unrelated.app")
    check("a different app at the conventional path is ignored", inspect([standard,personal]).workBuddyVersion == "5.99.0")
    try write(renamed,version:"5.11.3")
    try write(trash,version:"5.11.3")
    found = inspect([trash,renamed])
    check("registered or selected renamed app is used by its actual path",
          found.canStart && found.workBuddyURL?.path == SetupState.normalized(renamed).path)
    check("discarded WorkBuddy copies cannot be selected", inspect([trash]).workBuddyURL == nil)
    check("an unsigned copy with WorkBuddy metadata is rejected by the production verifier",
          SetupState.inspect(candidates: [renamed]).workBuddyURL == nil)
    let temporaryCoach = SetupState.inspect(candidates: [renamed], coachURL: root.appendingPathComponent("AppTranslocation/Clicktern.app"), verify: { _ in true })
    check("translocated Clicktern cannot start", temporaryCoach.needsInstallation && !temporaryCoach.canStart)
    let temporaryWorkBuddy = root.appendingPathComponent("AppTranslocation/WorkBuddy.app")
    try write(temporaryWorkBuddy, version: "5.11.3")
    let onImage = inspect([temporaryWorkBuddy])
    check("temporary WorkBuddy prompts installation", onImage.workBuddyOnInstallImage && !onImage.canStart)
    check("permanent running or registered copy takes precedence over a temporary copy", inspect([temporaryWorkBuddy,renamed]).canStart)
    try FileManager.default.removeItem(at: renamed)
    check("removing the selected app clears availability on next inspection", !inspect([renamed]).canStart)
}
try checkDiscovery()
let url=URL(fileURLWithPath:CommandLine.arguments[1])
let product=try JSONDecoder().decode(ProductInfo.self,from:Data(contentsOf:url))
check("package metadata and runtime fallback agree",product.version==ProductInfo.current.version && product.build==ProductInfo.current.build && product.testedWorkBuddyVersions==ProductInfo.current.testedWorkBuddyVersions)
let first = ProductInfo.firstCourseID
let allCourses = ["delivery", "reconcile", first, "weekly", "unlisted"]
var pilot = product
pilot.channel = "pilot"
pilot.pilotWorkBuddyVersions = ["5.12.2"]
check("partial retry history stays distinct from a verified version",
      pilot.record(for: "5.12.2") == .pilot && pilot.record(for: "5.11.3") == .tested)
pilot.courseIDs = [first, "reconcile", "delivery", "missing", "weekly", "reconcile"]
check("pilot shows available lessons once in manifest order",
      pilot.homeCourseIDs(available: allCourses) == [first, "reconcile", "delivery", "weekly"])
pilot.courseIDs = nil
check("pilot with missing manifest does not expose other courses", pilot.homeCourseIDs(available: allCourses).isEmpty)
for channel in ["release", "candidate"] {
    var customer = product
    customer.channel = channel
    customer.pilotWorkBuddyVersions = ["5.12.2"]
    check("customer does not claim pilot-only validation", customer.record(for: "5.12.2") == .unlisted)
    check("customer \(channel) only offers first course", customer.homeCourseIDs(available: allCourses) == [first])
    check("missing customer lesson gives an empty catalog", customer.homeCourseIDs(available: ["delivery"]).isEmpty)
}
var development = product
development.channel = "development"
check("development still offers local courses after first lesson",
      development.homeCourseIDs(available: allCourses) == [first, "delivery", "reconcile", "weekly", "unlisted"])
print("\(failures) failures")
exit(failures == 0 ? 0:1)
