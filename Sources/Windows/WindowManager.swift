import AppKit
import ApplicationServices

/// Moves and resizes the frontmost window.
///
/// This is the one place Tyland uses the Accessibility API, and it is honest about it: without the
/// grant every call here fails, so the feature reports itself unavailable rather than silently
/// doing nothing. `AXIsProcessTrusted()` is the whole gate.
@MainActor
enum WindowManager {
    /// Where a window can be put. Fractions of the visible frame, so it works on any display and
    /// respects the menu bar and the Dock without special-casing either.
    enum Position: String, CaseIterable, Identifiable {
        case left
        case right
        case top
        case bottom
        case topLeft
        case topRight
        case bottomLeft
        case bottomRight
        case maximize
        case centre

        var id: String { rawValue }

        var title: String {
            switch self {
            case .left: return "Left half"
            case .right: return "Right half"
            case .top: return "Top half"
            case .bottom: return "Bottom half"
            case .topLeft: return "Top left"
            case .topRight: return "Top right"
            case .bottomLeft: return "Bottom left"
            case .bottomRight: return "Bottom right"
            case .maximize: return "Fill"
            case .centre: return "Centre"
            }
        }

        var symbol: String {
            switch self {
            case .left: return "rectangle.lefthalf.filled"
            case .right: return "rectangle.righthalf.filled"
            case .top: return "rectangle.tophalf.filled"
            case .bottom: return "rectangle.bottomhalf.filled"
            case .topLeft: return "rectangle.inset.topleft.filled"
            case .topRight: return "rectangle.inset.topright.filled"
            case .bottomLeft: return "rectangle.inset.bottomleft.filled"
            case .bottomRight: return "rectangle.inset.bottomright.filled"
            case .maximize: return "rectangle.fill"
            case .centre: return "rectangle.center.inset.filled"
            }
        }

        /// Pure, and the only interesting arithmetic here — so `--self-test` drives it directly.
        func frame(in visible: CGRect, gap: CGFloat) -> CGRect {
            let half = CGRect(
                x: visible.minX, y: visible.minY,
                width: visible.width / 2, height: visible.height / 2
            )
            let full: CGRect
            switch self {
            case .left:
                full = CGRect(x: visible.minX, y: visible.minY,
                              width: visible.width / 2, height: visible.height)
            case .right:
                full = CGRect(x: visible.midX, y: visible.minY,
                              width: visible.width / 2, height: visible.height)
            case .top:
                full = CGRect(x: visible.minX, y: visible.midY,
                              width: visible.width, height: visible.height / 2)
            case .bottom:
                full = CGRect(x: visible.minX, y: visible.minY,
                              width: visible.width, height: visible.height / 2)
            case .topLeft:
                full = half.offsetBy(dx: 0, dy: visible.height / 2)
            case .topRight:
                full = half.offsetBy(dx: visible.width / 2, dy: visible.height / 2)
            case .bottomLeft:
                full = half
            case .bottomRight:
                full = half.offsetBy(dx: visible.width / 2, dy: 0)
            case .maximize:
                full = visible
            case .centre:
                let size = CGSize(width: visible.width * 0.62, height: visible.height * 0.72)
                full = CGRect(
                    x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                    width: size.width, height: size.height
                )
            }
            // The gap is inset on all sides, then clamped: a gap larger than half the screen would
            // otherwise produce a negative size and AX would silently refuse the whole call.
            let inset = min(gap, min(full.width, full.height) / 4)
            return full.insetBy(dx: inset, dy: inset)
        }
    }

    static var isAvailable: Bool { AXIsProcessTrusted() }

    /// Detached, because the consent prompt blocks — the same hazard that once stalled every
    /// MainActor task in this process with no error anywhere.
    static func requestAccess() {
        Task.detached {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
    }

    /// The app that was frontmost. Not ours: the island is a non-activating panel, so whatever the
    /// user was working in is still the frontmost app when they click a snap button.
    private static func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXFocusedWindowAttribute as CFString, &window
        ) == .success else { return nil }
        guard let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return (window as! AXUIElement)
    }

    /// Which screen the window is mostly on, so snapping does not teleport it to the main display.
    private static func screen(containing frame: CGRect) -> NSScreen? {
        NSScreen.screens.max { left, right in
            left.frame.intersection(frame).area < right.frame.intersection(frame).area
        } ?? NSScreen.main
    }

    @discardableResult
    static func snap(_ position: Position, gap: CGFloat) -> Bool {
        guard isAvailable, let window = focusedWindow() else { return false }
        guard let current = frame(of: window),
              let screen = screen(containing: current)
        else { return false }

        // AX works in a top-left origin space; NSScreen works bottom-left. Converting through the
        // *primary* screen's height is the only correct pivot — using the window's own screen puts
        // every secondary display's window off by the difference in heights.
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let visible = screen.visibleFrame
        let target = position.frame(in: visible, gap: gap)
        let axTarget = CGPoint(x: target.minX, y: primaryTop - target.maxY)

        // Size first, then position: a window that is still too wide gets its position clamped by
        // the window server, and the result lands slightly off. Then size again, because some apps
        // refuse the first resize until the position is legal.
        setSize(window, target.size)
        setPosition(window, axTarget)
        setSize(window, target.size)
        return true
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success
        else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        // Back into NSScreen's bottom-left space.
        return CGRect(x: origin.x, y: primaryTop - origin.y - size.height,
                      width: size.width, height: size.height)
    }

    private static func setPosition(_ window: AXUIElement, _ point: CGPoint) {
        var value = point
        guard let ax = AXValueCreate(.cgPoint, &value) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, ax)
    }

    private static func setSize(_ window: AXUIElement, _ size: CGSize) {
        var value = size
        guard let ax = AXValueCreate(.cgSize, &value) else { return }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, ax)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
