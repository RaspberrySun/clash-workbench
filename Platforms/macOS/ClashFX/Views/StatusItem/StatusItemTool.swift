//
//  StatusItemTool.swift
//  ClashX Pro
//
//  Created by yicheng on 2023/3/1.
//  Copyright © 2023 west2online. All rights reserved.
//

import AppKit

enum StatusItemTool {
    struct BuiltInMenuIcon {
        let id: String
        let title: String
        let resourceName: String
        var isTemplate: Bool = true
    }

    static let defaultMenuIconID = "cat-blue"
    static let defaultIcon = BuiltInMenuIcon(
        id: defaultMenuIconID, title: NSLocalizedString("Blue Cat", comment: ""),
        resourceName: "menu-cat-blue", isTemplate: false
    )
    static let customMenuIconID = "custom"
    static let customImagePath = kConfigFolderPath + "menuImage.png"

    private static let classicIcon = BuiltInMenuIcon(
        id: "classic-profile", title: NSLocalizedString("Classic Face", comment: ""), resourceName: "menu_icon@2x"
    )
    static let builtInMenuIcons: [BuiltInMenuIcon] = [
        BuiltInMenuIcon(id: "cat-outline-face", title: NSLocalizedString("Outline Face Cat", comment: ""), resourceName: "menu-cat-outline-face"),
        BuiltInMenuIcon(id: "cat-filled-face", title: NSLocalizedString("Filled Face Cat", comment: ""), resourceName: "menu-cat-filled-face"),
        BuiltInMenuIcon(id: "cat-lightning-solid", title: NSLocalizedString("Lightning Cat", comment: ""), resourceName: "menu-cat-lightning-solid"),
        BuiltInMenuIcon(id: "cat-network", title: NSLocalizedString("Network Nodes", comment: ""), resourceName: "menu-cat-network"),
        BuiltInMenuIcon(id: "cat-shield", title: NSLocalizedString("Shield Cat", comment: ""), resourceName: "menu-cat-shield"),
        BuiltInMenuIcon(id: "cat-lightning-outline", title: NSLocalizedString("Bolt Outline", comment: ""), resourceName: "menu-cat-lightning-outline"),
        classicIcon
    ]

    static var selectedMenuIconID: String {
        if UserDefaults.standard.object(forKey: "selectedMenuIconID") == nil,
           FileManager.default.fileExists(atPath: customImagePath) {
            return customMenuIconID
        }
        let id = Settings.selectedMenuIconID
        return id == "default" ? defaultMenuIconID : id
    }

    static var isDefaultMenuIconSelected: Bool {
        selectedMenuIconID == defaultMenuIconID
    }

    /// Must be accessed on main thread only.
    static var menuImage: NSImage = loadMenuImage()

    static func loadMenuImage() -> NSImage {
        let selectedID = selectedMenuIconID
        if selectedID == customMenuIconID,
           let image = loadCustomMenuIcon() {
            return image
        }
        if let builtInIcon = builtInMenuIcons.first(where: { $0.id == selectedID }),
           let image = loadBuiltInMenuIcon(builtInIcon) {
            return image
        }
        return loadDefaultMenuIcon()
    }

    static func loadDefaultPreviewIcon() -> NSImage {
        loadDefaultMenuIcon()
    }

    static func selectDefaultMenuIcon() {
        Settings.selectedMenuIconID = defaultMenuIconID
        reloadMenuImage()
    }

    static func selectCustomMenuIcon() {
        Settings.selectedMenuIconID = customMenuIconID
        reloadMenuImage()
    }

    static func selectBuiltInMenuIcon(id: String) {
        Settings.selectedMenuIconID = id
        reloadMenuImage()
    }

    static func loadBuiltInMenuIcon(_ icon: BuiltInMenuIcon) -> NSImage? {
        let folder: String? = icon.id == classicIcon.id ? nil : "MenuIcons"
        guard let imagePath = Bundle.main.path(forResource: icon.resourceName, ofType: "png", inDirectory: folder),
              let image = NSImage(contentsOfFile: imagePath) else {
            return nil
        }
        image.isTemplate = icon.isTemplate
        return image
    }

    private static func loadCustomMenuIcon() -> NSImage? {
        guard let image = NSImage(contentsOfFile: customImagePath) else { return nil }
        image.isTemplate = true
        return image
    }

    private static func loadDefaultMenuIcon() -> NSImage {
        loadBuiltInMenuIcon(defaultIcon) ?? loadBuiltInMenuIcon(classicIcon) ?? NSImage()
    }

    static func reloadMenuImage() {
        menuImage = loadMenuImage()
    }

    static let font: NSFont = {
        let fontSize: CGFloat = 9
        let font: NSFont
        if let fontName = UserDefaults.standard.string(forKey: "kStatusMenuFontName"),
           let f = NSFont(name: fontName, size: fontSize) {
            font = f
        } else {
            font = NSFont.menuBarFont(ofSize: fontSize)
        }
        return font
    }()

    static let speedFont = font
}
