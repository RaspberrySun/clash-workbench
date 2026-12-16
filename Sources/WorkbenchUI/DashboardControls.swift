import AppKit
import SwiftUI

/// Native text segments keep the header's size independent of live dashboard data.
/// SwiftUI's segmented picker otherwise remeasures a hosted view for each label.
struct DashboardSegments: NSViewRepresentable {
    let title: String
    let labels: [String]
    @Binding var selection: Int

    final class Coordinator: NSObject {
        var selection: Binding<Int>

        init(_ selection: Binding<Int>) { self.selection = selection }

        @MainActor @objc func choose(_ sender: NSSegmentedControl) {
            let index = sender.selectedSegment
            guard index >= 0, index != selection.wrappedValue else { return }
            selection.wrappedValue = index
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($selection) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: labels, trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.choose(_:)))
        control.segmentDistribution = .fillEqually
        control.setAccessibilityLabel(title)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        if control.segmentCount != labels.count { control.segmentCount = labels.count }
        for (index, label) in labels.enumerated() where control.label(forSegment: index) != label {
            control.setLabel(label, forSegment: index)
        }
        if control.selectedSegment != selection { control.selectedSegment = selection }
    }
}

/// A retained hosting view can stay mounted after the window stops drawing.
/// Observe its actual window, not application focus: another window may partially cover it.
struct DashboardVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.visibility = $visible
        return probe
    }

    func updateNSView(_ view: Probe, context: Context) { view.visibility = $visible }

    final class Probe: NSView {
        var visibility: Binding<Bool>?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            if let window {
                for name in [NSWindow.didChangeOcclusionStateNotification,
                             NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
                    center.addObserver(self, selector: #selector(windowChanged(_:)), name: name, object: window)
                }
            }
            scheduleUpdate()
        }

        @objc private func windowChanged(_ notification: Notification) { scheduleUpdate() }

        private func scheduleUpdate() {
            // Read the final state after AppKit finishes the current window transition.
            DispatchQueue.main.async { [weak self] in
                guard let self, let visibility = self.visibility else { return }
                let visible = self.window.map {
                    $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible)
                } ?? false
                if visibility.wrappedValue != visible { visibility.wrappedValue = visible }
            }
        }
    }
}
