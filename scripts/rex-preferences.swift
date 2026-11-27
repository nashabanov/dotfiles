import AppKit

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try Data(contentsOf: url)
let preferences = try PropertyListSerialization.propertyList(from: data, format: nil)
guard let settings = preferences as? [String: Any] else {
    fatalError("Expected a dictionary of Rex preferences")
}

let bundleID = "com.superlogical.rex"
if !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
    print("Skipped Rex preferences because Rex is open. Quit Rex, then run this from the dotfiles directory:")
    print("  /usr/bin/swift scripts/rex-preferences.swift rex/preferences.plist")
    exit(0)
}

let domain = bundleID as CFString
CFPreferencesSetMultiple(settings as CFDictionary, nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
    fatalError("Could not save Rex preferences")
}
