import SuisuiCore
import SwiftUI
import os
#if canImport(AppKit)
import AppKit
#endif

struct ProjectBoardTodayRefreshLifecycleModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var boundaryRefreshTask: Task<Void, Never>?
    let refresh: () -> Void

    func body(content: Content) -> some View {
        // Keep time-driven refreshes outside ProjectBoardView's already-large
        // modifier chain so Swift can type-check the view while the live app
        // still crosses day, timezone, locale, and activation boundaries.
        content
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                refreshAndRescheduleBoundary()
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
                refreshAndRescheduleBoundary()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
                refreshAndRescheduleBoundary()
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in
                refreshAndRescheduleBoundary()
            }
            .onAppear {
                scheduleBoundaryRefreshIfActive()
            }
            .onDisappear {
                cancelBoundaryRefresh()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else {
                    cancelBoundaryRefresh()
                    return
                }
                refreshAndRescheduleBoundary()
            }
    }

    private func refreshAndRescheduleBoundary() {
        guard scenePhase == .active else {
            return
        }
        refresh()
        scheduleBoundaryRefreshIfActive()
    }

    private func scheduleBoundaryRefreshIfActive() {
        cancelBoundaryRefresh()
        guard scenePhase == .active else {
            return
        }

        let boundary = DailyPlanningReviewRefreshSchedule.nextStrictBoundary(
            after: Date(),
            calendar: .current
        )
        let nanoseconds = UInt64(max(boundary.timeIntervalSinceNow, 0) * 1_000_000_000)
        boundaryRefreshTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: nanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled, scenePhase == .active else {
                return
            }

            refresh()
            scheduleBoundaryRefreshIfActive()
        }
    }

    private func cancelBoundaryRefresh() {
        boundaryRefreshTask?.cancel()
        boundaryRefreshTask = nil
    }
}

#if canImport(AppKit)
/// What SwiftUI cannot say about a window: a minimum size that also holds when
/// another program resizes it, a toolbar without a second title, and the real
/// width the layout has to work with.
struct ProjectBoardWindowBridge: NSViewRepresentable {
    let onWindowWidthChanged: (CGFloat) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ProjectBoardWindowBridgeView(frame: .zero)
        view.onWindowWidthChanged = onWindowWidthChanged
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? ProjectBoardWindowBridgeView)?.onWindowWidthChanged = onWindowWidthChanged
    }
}

private final class ProjectBoardWindowBridgeView: NSView {
    var onWindowWidthChanged: ((CGFloat) -> Void)?
    private let runtimeDiagnosticLogger = Logger(subsystem: "dev.suisui.app", category: "runtime")
    private var reconcileDepth = 0
    private var maxReconcileDepth = 0
    private var observedWindowWidth: CGFloat?
    private var reportedContentLayoutSize: NSSize?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        reconcileWindow()
    }

    override func layout() {
        super.layout()
        reconcileWindow()
    }

    private func reconcileWindow() {
        // Growing the window lays this view out again. The depth stays
        // observable for the runtime smoke, and nested passes do nothing.
        reconcileDepth += 1
        defer { reconcileDepth -= 1 }
        if reconcileDepth > maxReconcileDepth {
            maxReconcileDepth = reconcileDepth
            runtimeDiagnosticLogger.notice(
                "suisui.toolbar.layout.maxDepth=\(self.maxReconcileDepth, privacy: .public)"
            )
        }
        guard reconcileDepth == 1 else { return }

        enforceProjectBoardWindowMinimumSize()
        simplifyToolbar()
        reportWindowWidthIfChanged()
    }

    /// The place switcher names the screen, so a title beside it would repeat
    /// it, and text under every symbol would double the toolbar height.
    private func simplifyToolbar() {
        guard let window else { return }
        if window.titleVisibility != .hidden {
            window.titleVisibility = .hidden
        }
        if let toolbar = window.toolbar, toolbar.displayMode != .iconOnly {
            toolbar.displayMode = .iconOnly
        }
    }

    private func reportWindowWidthIfChanged() {
        guard let width = window?.frame.width, width != observedWindowWidth else {
            return
        }
        observedWindowWidth = width
        onWindowWidthChanged?(width)
    }

    private func enforceProjectBoardWindowMinimumSize() {
        guard let window else {
            return
        }

        // AX-driven resizes can bypass SwiftUI's content fitting constraint.
        // The product contract is expressed in content coordinates; titlebar
        // and toolbar height vary per window and must not consume the usable
        // smallest supported board area.
        let minimumContentSize = NSSize(
            width: ProjectBoardWindowMetrics.minWidth,
            height: ProjectBoardWindowMetrics.minHeight
        )
        if window.contentMinSize != minimumContentSize {
            window.contentMinSize = minimumContentSize
        }

        let minimumFrameSize = window.frameRect(
            forContentRect: NSRect(origin: .zero, size: minimumContentSize)
        ).size
        if window.minSize != minimumFrameSize {
            window.minSize = minimumFrameSize
        }

        let currentContentRect = window.contentRect(forFrameRect: window.frame)
        let constrainedContentSize = NSSize(
            width: max(currentContentRect.width, minimumContentSize.width),
            height: max(currentContentRect.height, minimumContentSize.height)
        )
        guard constrainedContentSize != currentContentRect.size else {
            reportContentLayoutSizeIfRequested(window)
            return
        }

        var constrainedFrame = window.frameRect(
            forContentRect: NSRect(origin: currentContentRect.origin, size: constrainedContentSize)
        )
        // Growing upward preserves the titlebar position and avoids moving a
        // window under the pointer while the layout pass is re-entered.
        constrainedFrame.origin.x = window.frame.minX
        constrainedFrame.origin.y = window.frame.maxY - constrainedFrame.height
        window.setFrame(constrainedFrame, display: true)
        reportContentLayoutSizeIfRequested(window)
    }

    private func reportContentLayoutSizeIfRequested(_ window: NSWindow) {
        guard let rawPath = ProcessInfo.processInfo.environment[
            "SUISUI_LAYOUT_STABILITY_WINDOW_CONTENT_SIZE_PATH"
        ], rawPath.isEmpty == false else {
            return
        }

        let contentLayoutSize = window.contentLayoutRect.size
        guard contentLayoutSize != reportedContentLayoutSize else {
            return
        }
        reportedContentLayoutSize = contentLayoutSize

        // Runtime layout evidence needs the usable content size after titlebar
        // and toolbar subtraction. Production runs do no file I/O because the
        // opt-in evidence path is absent.
        let payload = "\(Int(contentLayoutSize.width.rounded())) \(Int(contentLayoutSize.height.rounded()))\n"
        try? payload.write(
            toFile: rawPath,
            atomically: true,
            encoding: .utf8
        )
    }
}
#else
struct ProjectBoardWindowBridge: View {
    let onWindowWidthChanged: (CGFloat) -> Void

    var body: some View {
        EmptyView()
    }
}
#endif
