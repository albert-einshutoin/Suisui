import AppKit
import XCTest

/// What a hosted view really laid out, read through accessibility.
@MainActor
struct LaidOutDesk {
    struct Element {
        let identifier: String
        let label: String
        /// Top-left origin, so a later hour has a larger `minY`.
        let frame: CGRect
    }

    let window: NSWindow
    let elements: [Element]

    /// An unordered window gives SwiftUI a real layout pass without showing
    /// anything on, or taking focus from, the user's desktop.
    init(hosting host: NSView) {
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // SwiftUI only builds accessibility elements once a client asks for them.
        NSApplication.shared.perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"),
            with: true,
            with: "AXEnhancedUserInterface"
        )
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        host.layoutSubtreeIfNeeded()
        self.window = window
        elements = Self.collect(from: host)
    }

    func frame(
        _ identifier: String,
        labelled label: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> CGRect {
        let match = elements.first {
            guard let label else { return $0.identifier == identifier }
            guard identifier.isEmpty == false else { return $0.label == label }
            return $0.identifier.hasPrefix(identifier) && $0.label.contains(label)
        }
        return try XCTUnwrap(
            match?.frame,
            "\(identifier) \(label ?? "") was not laid out; found \(elements.map { $0.identifier + "|" + $0.label })",
            file: file,
            line: line
        )
    }

    private static func collect(from root: NSView) -> [Element] {
        var found: [Element] = []
        var pending: [Any] = root.accessibilityChildren() ?? []
        while let next = pending.popLast() {
            // SwiftUI's own nodes answer the accessibility getters without
            // declaring `NSAccessibilityProtocol`, so they are read by key.
            guard let element = next as? NSObject else { continue }
            let frame = (value("accessibilityFrame", of: element) as? NSValue)?.rectValue ?? .zero
            found.append(Element(
                identifier: value("accessibilityIdentifier", of: element) as? String ?? "",
                label: [value("accessibilityLabel", of: element), value("accessibilityValue", of: element)]
                    .compactMap { $0 as? String }
                    .joined(),
                frame: CGRect(x: frame.minX, y: -frame.maxY, width: frame.width, height: frame.height)
            ))
            pending.append(contentsOf: value("accessibilityChildren", of: element) as? [Any] ?? [])
        }
        return found
    }

    private static func value(_ getter: String, of element: NSObject) -> Any? {
        element.responds(to: NSSelectorFromString(getter)) ? element.value(forKey: getter) : nil
    }
}
