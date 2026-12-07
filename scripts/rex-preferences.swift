import AppKit

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try Data(contentsOf: url)
let preferences = try PropertyListSerialization.propertyList(from: data, format: nil)
guard let settings = preferences as? [String: Any] else {
    fatalError("Expected a dictionary of Rex preferences")
}

let bundleID = "com.superlogical.rex"
let domain = bundleID as CFString
func applyLiveSettings(to app: NSRunningApplication) throws {
    guard let bundle = app.bundleURL else { throw LiveError("Could not locate the running Rex bundle") }
    let cli = bundle.appendingPathComponent("Contents/Helpers/Rex Server.rex/Contents/MacOS/rex")
    func run(_ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = cli
        // A shell inside Rex may point at a remote server or another client.
        process.environment = ProcessInfo.processInfo.environment.filter {
            !["REX_SERVER", "REX_CLIENT", "REX_BLOCK", "REX_SESSION"].contains($0.key)
        }
        process.arguments = ["--autostart=false"] + arguments
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LiveError("rex " + arguments.joined(separator: " ") + " exited with status \(process.terminationStatus)")
        }
        return data
    }

    let data = try run(["client", "ls", "--json"])
    let response = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let clients = response?["clients"] as? [[String: Any]] ?? []
    let local = clients.filter { client in
        let info = client["info"] as? [String: Any]
        let peer = client["principal"] as? [String: Any]
        return info?["kind"] as? String == "app" && peer?["transport"] as? String == "unix"
            && peer?["pid"] as? Int32 == app.processIdentifier
    }
    guard local.count == 1, let target = local.first?["client_id"] as? String else {
        throw LiveError("Could not identify the running Mac app on the local Rex server")
    }

    // Keep preferences.plist as the source for both live and first-launch settings.
    func apply(_ action: String, _ value: String) throws {
        _ = try run(["-C", target, "do", "client.setting." + action, "value=" + value])
    }
    let direct = [
        ("Workspace.terminalFontName", "terminal.typography.font"),
        ("Workspace.terminalFontPointSize", "terminal.typography.size"),
        ("Workspace.terminalCursorStyle", "terminal.cursor.style"),
        ("Workspace.lightThemeID", "themes.light.palette"),
    ]
    for (key, action) in direct {
        if let value = settings[key] { try apply(action, String(describing: value)) }
    }
    if let position = settings["Workspace.notificationPosition"] as? String {
        try apply("notifications.overview.position", position.replacingOccurrences(of: "-", with: "_"))
    }
    if settings["Workspace.tabStyle"] as? String == "horizontal" && settings["Workspace.tabBarEdge"] as? String == "top" {
        try apply("interface.toolbar.layout", "above")
    }
    if settings["Workspace.tabIconTintMode"] as? String == "off" { try apply("interface.tabs.color", "never") }
    if settings["Workspace.interfaceStyle"] as? String == "blendTheme" { try apply("interface.appearance.tint", "true") }
    if let dark = settings["Workspace.darkThemeID"] as? String,
       let saved = CFPreferencesCopyAppValue("Workspace.customThemes" as CFString, domain) as? Data,
       let themes = try JSONSerialization.jsonObject(with: saved) as? [[String: Any]],
       themes.contains(where: { $0["id"] as? String == dark }) {
        try apply("themes.dark.palette", dark)
    }
}

struct LiveError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
if let app = apps.first {
    do {
        guard apps.count == 1 else { throw LiveError("Multiple local Rex apps are running") }
        try applyLiveSettings(to: app)
        print("Applied live settings. For the complete profile, quit Rex and run:")
    } catch {
        fputs("Rex live settings incomplete: \(error.localizedDescription)\n", stderr)
        fputs("Quit Rex to apply the complete profile, then run:\n", stderr)
        fputs("  /usr/bin/swift scripts/rex-preferences.swift rex/preferences.plist\n", stderr)
        exit(EX_TEMPFAIL)
    }
    print("  /usr/bin/swift scripts/rex-preferences.swift rex/preferences.plist")
    exit(0)
}

// Let Rex derive pane opacity from the saved fade mode, including on existing installs.
let paneOpacityOverrides = [
    "Workspace.inactivePaneSurfaceOpacity",
    "Workspace.inactivePaneContentOpacity",
].filter { settings[$0] == nil }
CFPreferencesSetMultiple(settings as CFDictionary, paneOpacityOverrides as CFArray, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
    fatalError("Could not save Rex preferences")
}
