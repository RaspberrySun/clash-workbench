import AppKit

/// Checks the Workbench release feed and presents the result in the app.
@MainActor public final class WorkbenchUpdateMonitor: NSObject {
    private weak var menuItem: NSMenuItem?
    private var timer: Timer?
    private var checking = false
    private var wantsResult = false
    private var update: WorkbenchUpdate?

    public var availableVersion: String? { update?.version }

    public init(menuItem: NSMenuItem) {
        self.menuItem = menuItem
        super.init()
        menuItem.target = self
        menuItem.action = #selector(menuCheck(_:))
        refreshMenu()
    }

    public func start() {
        guard timer == nil, WorkbenchUpdateChecker.installedVersion != nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 12 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(showResult: false) }
        }
        timer.tolerance = 15 * 60
        self.timer = timer
        check(showResult: false)
    }

    public func checkNow() {
        if let update {
            showUpdate(update)
        } else {
            check(showResult: true)
        }
    }

    @objc private func menuCheck(_ sender: NSMenuItem) {
        check(showResult: true)
    }

    private func check(showResult: Bool) {
        guard WorkbenchUpdateChecker.installedVersion != nil else {
            if showResult {
                showAlert(NSLocalizedString("Development Build", comment: ""),
                          detail: NSLocalizedString("This build has no release version. You can check GitHub for published versions.", comment: ""),
                          page: WorkbenchUpdateChecker.releasesURL)
            }
            return
        }
        wantsResult = wantsResult || showResult
        guard !checking else {
            refreshMenu()
            return
        }
        checking = true
        refreshMenu()
        Task { [weak self] in
            let result: Result<WorkbenchUpdate?, Error>
            do {
                result = .success(try await WorkbenchUpdateChecker.check())
            } catch {
                result = .failure(error)
            }
            self?.finish(result)
        }
    }

    private func finish(_ result: Result<WorkbenchUpdate?, Error>) {
        checking = false
        let showResult = wantsResult
        wantsResult = false
        if case .success(let candidate) = result {
            update = candidate
        }
        refreshMenu()
        guard showResult else { return }

        switch result {
        case .success(let candidate):
            if let candidate {
                showUpdate(candidate)
            } else {
                let current = WorkbenchUpdateChecker.installedVersion ?? ""
                showAlert(NSLocalizedString("Your Workbench Is Up to Date", comment: ""),
                          detail: String(format: NSLocalizedString("You are using %@.", comment: ""), current))
            }
        case .failure:
            showAlert(NSLocalizedString("Could Not Check for Updates", comment: ""),
                      detail: NSLocalizedString("Try again when GitHub is reachable.", comment: ""),
                      page: WorkbenchUpdateChecker.releasesURL)
        }
    }

    private func refreshMenu() {
        if checking && wantsResult {
            menuItem?.title = NSLocalizedString("Checking for Updates…", comment: "")
        } else if let version = update?.version {
            menuItem?.title = String(format: NSLocalizedString("Workbench %@ available", comment: ""), version)
        } else {
            menuItem?.title = NSLocalizedString("Check for Workbench Updates…", comment: "")
        }
    }

    private func showUpdate(_ update: WorkbenchUpdate) {
        let installed = WorkbenchUpdateChecker.installedVersion ?? ""
        showAlert(NSLocalizedString("Workbench Update Available", comment: ""),
                  detail: String(format: NSLocalizedString("Workbench %@ is available. You are using %@.", comment: ""), update.version, installed),
                  download: update.downloadURL, page: update.pageURL)
    }

    private func showAlert(_ title: String, detail: String, download: URL? = nil, page: URL? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        var actions: [URL] = []
        if let download {
            alert.addButton(withTitle: NSLocalizedString("Download Update", comment: ""))
            actions.append(download)
        }
        if let page {
            alert.addButton(withTitle: NSLocalizedString("Release Notes", comment: ""))
            actions.append(page)
        }
        let close = alert.addButton(withTitle: NSLocalizedString("Close", comment: ""))
        if !actions.isEmpty { close.keyEquivalent = "\u{1b}" }
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        if actions.indices.contains(response) {
            NSWorkspace.shared.open(actions[response])
        }
    }
}
