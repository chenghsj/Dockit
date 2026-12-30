import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class PopupState {
    /// From the top left of the view. SwiftUI only reports hovering in active apps, and this one rarely is.
    var pointer: CGPoint?
    var isShown = false
    /// Where each app is, in the same coordinates, by its place in the list.
    @ObservationIgnored var frames: [Int: CGRect] = [:]
}

/// A small tray of apps in the style of the Dock.
struct PopupView: View {
    let contents: GroupContents
    let state: PopupState
    /// The side it grows from.
    let anchor: UnitPoint
    let open: (GroupContents.App) -> Void

    /// Room for the shadow, and above the tray for the name of an app in the top row.
    static let margin: CGFloat = 40
    private static let cell = CGSize(width: 66, height: 70)

    private var columns: Int {
        let count = contents.apps.count
        return count <= 4 ? max(count, 1) : min(max(Int(Double(count).squareRoot().rounded(.up)), 4), 7)
    }

    var body: some View {
        let rows = (contents.apps.count + columns - 1) / columns
        ScrollView(rows > 5 ? .vertical : []) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cell.width), spacing: 0), count: columns), spacing: 0) {
                ForEach(Array(contents.apps.enumerated()), id: \.offset) { index, app in
                    PopupItem(app: app, index: index, state: state) { open(app) }.frame(height: Self.cell.height)
                }
            }
        }
        .scrollDisabled(rows <= 5)
        .scrollClipDisabled(rows <= 5)
        .frame(width: CGFloat(columns) * Self.cell.width, height: CGFloat(min(rows, 5)) * Self.cell.height)
        .padding(8)
        .modifier(Tray())
        .scaleEffect(state.isShown ? 1 : 0.9, anchor: anchor)
        .opacity(state.isShown ? 1 : 0)
        .padding(Self.margin)
        .overlay(alignment: .topLeading) {
            NameLabel(contents: contents, state: state, width: CGFloat(columns) * Self.cell.width + 16 + 2 * Self.margin)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(contents.name)
    }
}

/// The name of the app under the pointer, above its icon like the Dock's own.
private struct NameLabel: View {
    let contents: GroupContents
    let state: PopupState
    let width: CGFloat

    private var hovered: (name: String, frame: CGRect)? {
        // Both are read every time, so that a change to either one is noticed.
        let isShown = state.isShown
        guard let pointer = state.pointer, isShown,
              let (index, frame) = state.frames.first(where: { $0.value.contains(pointer) }),
              contents.apps.indices.contains(index) else { return nil }
        return (contents.apps[index].name, frame)
    }

    var body: some View {
        // Always there and only made visible: a view put in later did not show in this window.
        let hovered = hovered
        Above(center: hovered?.frame.midX ?? width / 2, bottom: (hovered?.frame.minY ?? 48) - 12) {
            Text(hovered?.name ?? " ")
                .font(.system(size: 14))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 4.5)
                .modifier(NameTag())
        }
        .frame(width: width)
        .opacity(hovered == nil ? 0 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Puts its one view above a place, centered as far as there is room. Places are from the top left.
private struct Above: Layout {
    let center: CGFloat
    let bottom: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width - 8, height: nil))
        let x = min(max(center - size.width / 2, 4), bounds.width - size.width - 4)
        subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + bottom - size.height), proposal: ProposedViewSize(size))
    }
}

/// The Dock's own label: a light pill with a small pointer underneath, the same over any background.
private struct NameTag: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .foregroundStyle(colorScheme == .dark ? Color.white : Color.black.opacity(0.85))
            .padding(.bottom, Bubble.pointer)
            .background(colorScheme == .dark ? Color(white: 0.24).opacity(0.94) : Color(white: 0.89).opacity(0.94), in: Bubble())
    }
}

private struct Bubble: Shape {
    static let pointer: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - Self.pointer)
        var path = Path(roundedRect: body, cornerRadius: body.height / 2, style: .continuous)
        // Points at the icon, with a tip that is not sharp.
        let half: CGFloat = 7
        path.move(to: CGPoint(x: rect.midX - half, y: body.maxY - 0.5))
        path.addLine(to: CGPoint(x: rect.midX - 1.5, y: rect.maxY - 1.2))
        path.addQuadCurve(to: CGPoint(x: rect.midX + 1.5, y: rect.maxY - 1.2), control: CGPoint(x: rect.midX, y: rect.maxY + 0.3))
        path.addLine(to: CGPoint(x: rect.midX + half, y: body.maxY - 0.5))
        path.closeSubpath()
        return path
    }
}

/// The same glass as the Dock where the system has it.
private struct Tray: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        } else {
            content.background(.regularMaterial, in: shape)
                .overlay { shape.strokeBorder(.white.opacity(0.25), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        }
    }
}

private struct PopupItem: View {
    let app: GroupContents.App
    let index: Int
    let state: PopupState
    /// The Dock's own setting for the dots under open apps.
    private let showsIndicator = CFPreferencesCopyAppValue(
        "show-process-indicators" as CFString, "com.apple.dock" as CFString
    ) as? Bool ?? true
    let open: () -> Void
    @State private var frame = CGRect.zero

    private var isHovered: Bool { state.pointer.map(frame.contains) ?? false }
    private var isRunning: Bool {
        guard showsIndicator, let identifier = app.bundleIdentifier else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty
    }

    var body: some View {
        // Clicks come from the window, since buttons get none while another app is active.
        // This one is for assistive apps.
        Button(action: open) {
            // Only icons, like the Dock itself.
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url?.path ?? app.path))
                .resizable().frame(width: 54, height: 54)
                .padding(.horizontal, 4)
                // The icon is in the middle, with the same room above and below. The dot is in the room below.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    Circle().fill(.primary.opacity(isRunning ? 0.55 : 0)).frame(width: 3.5, height: 3.5).padding(.bottom, 2.5)
                }
            // Marked like an item in the Dock's own stacks. The corners follow those of the tray.
            .background(.primary.opacity(isHovered ? 0.09 : 0), in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            frame = $0
            state.frames[index] = $0
        }
        .accessibilityLabel(app.name)
        .accessibilityValue(isRunning ? Self.running : "")
    }
}

private extension PopupItem {
    /// The popup runs inside the small app of a group, which carries no translations of its own.
    static var running: String {
        let language = Locale.preferredLanguages.first ?? "en"
        if language.hasPrefix("zh-Hant") || language.hasPrefix("zh-TW") || language.hasPrefix("zh-HK") { return "執行中" }
        if language.hasPrefix("zh") { return "运行中" }
        if language.hasPrefix("ja") { return "実行中" }
        if language.hasPrefix("ko") { return "실행 중" }
        if language.hasPrefix("fr") { return "Ouverte" }
        if language.hasPrefix("de") { return "Geöffnet" }
        if language.hasPrefix("es") { return "Abierta" }
        return "Running"
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.2 : 0)
    }
}

extension GroupContents.App {
    /// Finds the app by its identifier if it has moved.
    var url: URL? {
        if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        return bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }
}
