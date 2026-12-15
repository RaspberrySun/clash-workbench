//
//  AppLogoTool.swift
//  ClashFX
//

import AppKit
import CoreServices

enum AppLogoTool {
    static let customLogoPath = kConfigFolderPath + "appLogo.png"
    private static let selectedLogoKey: String = {
        let isWorkbench = Bundle.main.object(forInfoDictionaryKey: "ClashWorkbenchEdition") as? Bool == true
        return isWorkbench ? "AppLogoTool.workbenchSelectedLogo" : "AppLogoTool.selectedLogo"
    }()
    private static let defaultLogoID = "default"
    private static let customLogoID = "custom"

    static let originalDefaultIcon: NSImage = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApp.applicationIconImage
    }()

    struct BuiltInLogo: Equatable {
        let id: String
        let title: String
    }

    static let builtInLogos = [
        BuiltInLogo(id: "orbit", title: NSLocalizedString("Orbit Cat", comment: "Built-in app icon")),
        BuiltInLogo(id: "mischief", title: NSLocalizedString("Mischief", comment: "Built-in app icon")),
        BuiltInLogo(id: "matcha", title: NSLocalizedString("Matcha", comment: "Built-in app icon")),
        BuiltInLogo(id: "sakura", title: NSLocalizedString("Sakura", comment: "Built-in app icon")),
        BuiltInLogo(id: "lucky-calico", title: NSLocalizedString("Lucky Cat", comment: "Built-in app icon")),
        BuiltInLogo(id: "astro", title: NSLocalizedString("Astro Cat", comment: "Built-in app icon")),
        BuiltInLogo(id: "diver", title: NSLocalizedString("Diver Cat", comment: "Built-in app icon")),
        BuiltInLogo(id: "synth", title: NSLocalizedString("Neon Cat", comment: "Built-in app icon")),
        BuiltInLogo(id: "doraemon", title: NSLocalizedString("Doraemon", comment: "Built-in app icon")),
        BuiltInLogo(id: "tom", title: NSLocalizedString("Tom Cat", comment: "Built-in app icon")),
        BuiltInLogo(id: "garfield", title: NSLocalizedString("Garfield", comment: "Built-in app icon"))
    ]

    static var selectedLogoID: String {
        // A saved choice may refer to a retired built-in icon.
        guard let id = UserDefaults.standard.string(forKey: selectedLogoKey),
              id == customLogoID || builtInLogos.contains(where: { $0.id == id }) else { return defaultLogoID }
        return id
    }

    static var isDefaultLogoSelected: Bool {
        selectedLogoID == defaultLogoID
    }

    static var canPersistBundleIcon: Bool {
        #if DEBUG
            return false
        #else
            let bundlePath = Bundle.main.bundlePath
            guard !bundlePath.contains("/DerivedData/"), !bundlePath.contains("/Build/Products/") else { return false }
            let signatureResourcesPath = Bundle.main.bundleURL
                .appendingPathComponent("Contents/_CodeSignature/CodeResources").path
            return !FileManager.default.fileExists(atPath: signatureResourcesPath)
        #endif
    }

    static var isDebugBuild: Bool {
        #if DEBUG
            return true
        #else
            return false
        #endif
    }

    static func loadCustomLogo() -> NSImage? {
        guard let image = NSImage(contentsOfFile: customLogoPath) else { return nil }
        return image
    }

    static func loadBuiltInLogo(_ logo: BuiltInLogo) -> NSImage? {
        guard let url = Bundle.main.url(forResource: logo.id, withExtension: "png", subdirectory: "AppIcons") else { return nil }
        return NSImage(contentsOf: url)
    }

    static func loadSelectedLogo() -> NSImage? {
        let selectedID = selectedLogoID
        if selectedID == customLogoID {
            return loadCustomLogo()
        }
        guard let logo = builtInLogos.first(where: { $0.id == selectedID }) else { return nil }
        return loadBuiltInLogo(logo)
    }

    @discardableResult
    static func selectDefaultLogo() -> Bool {
        UserDefaults.standard.set(defaultLogoID, forKey: selectedLogoKey)
        return applyLogo()
    }

    @discardableResult
    static func selectCustomLogo() -> Bool {
        UserDefaults.standard.set(customLogoID, forKey: selectedLogoKey)
        return applyLogo()
    }

    @discardableResult
    static func selectBuiltInLogo(id: String) -> Bool {
        UserDefaults.standard.set(id, forKey: selectedLogoKey)
        return applyLogo()
    }

    /// Apply the custom logo (or restore default) to the running application.
    @discardableResult
    static func applyLogo() -> Bool {
        let bundlePath = Bundle.main.bundlePath
        let didSetIcon: Bool
        let selectedLogo = loadSelectedLogo()
        let finalIcon: NSImage?
        if AutoUpgradeManager.shouldShowLabBadge {
            finalIcon = selectedLogo.flatMap { BundleIconImage.make(from: $0, addingLabBadge: true) }
                ?? BundleIconImage.make(from: originalDefaultIcon, addingLabBadge: true)
        } else {
            finalIcon = selectedLogo.flatMap { BundleIconImage.make(from: $0, addingLabBadge: false) }
        }

        if let finalIcon {
            NSApp.applicationIconImage = finalIcon
            didSetIcon = canPersistBundleIcon ? NSWorkspace.shared.setIcon(finalIcon, forFile: bundlePath) : true
        } else {
            NSApp.applicationIconImage = nil
            didSetIcon = canPersistBundleIcon ? NSWorkspace.shared.setIcon(nil, forFile: bundlePath) : true
        }

        if canPersistBundleIcon {
            LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        }
        NSWorkspace.shared.noteFileSystemChanged(bundlePath)
        refreshIconAppearanceCache()
        NotificationCenter.default.post(name: .appLogoDidChange, object: nil)
        return didSetIcon
    }

    private static func refreshIconAppearanceCache() {
        guard let iconAppearanceClass = NSClassFromString("SLSIconAppearanceConfiguration") as? NSObject.Type else { return }

        let fetchSelector = NSSelectorFromString("fetchCurrentIconAppearanceConfiguration")
        guard iconAppearanceClass.responds(to: fetchSelector),
              let config = iconAppearanceClass.perform(fetchSelector)?.takeUnretainedValue() as? NSObject else { return }

        let saveSelector = NSSelectorFromString("save")
        guard config.responds(to: saveSelector) else { return }
        config.perform(saveSelector)
    }
}
