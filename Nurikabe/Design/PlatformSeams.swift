import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

// Where iPhone, iPad, Mac, Apple TV and Vision Pro differ. Each seam says why
// the platform needs something else; the views call the seam, never `#if`.

extension View {
    /// `navigationBarTitleDisplayMode(.inline)`, which neither tvOS nor the Mac
    /// has: a television shows the system's title, a Mac window its title bar.
    @ViewBuilder
    func inlineNavigationTitle() -> some View {
        #if os(tvOS) || os(macOS)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// Hides a list's scroll background so the chart's ground shows. tvOS has
    /// no hideable background; there the list keeps the system's grouped look.
    @ViewBuilder
    func groundListBackground() -> some View {
        #if os(tvOS)
        self
        #else
        scrollContentBackground(.hidden)
        #endif
    }

    /// Makes focus (tvOS) or gaze (visionOS) visible on buttons that draw
    /// themselves. A custom style or `.plain` gets no focus effect on a
    /// television, and with a remote focus is the only cursor there is.
    func focusLift() -> some View {
        modifier(FocusLift())
    }

    /// A button drawn as a bare icon or label (the game's tools, a card's
    /// close cross). The Mac's default style would box it in a grey bezel,
    /// Vision Pro's in a tinted pill; borderless keeps the gaze highlight.
    @ViewBuilder
    func bareButton() -> some View {
        #if os(macOS) || os(visionOS)
        buttonStyle(.borderless)
        #else
        self
        #endif
    }

    /// A list row that only shows text. A television scrolls by moving
    /// focus, so on tvOS each such row takes focus, or everything below the
    /// first screen is out of reach (Statistics, Settings). Elsewhere it is
    /// the row as it was.
    @ViewBuilder
    func readableRow() -> some View {
        #if os(tvOS)
        focusLift().focusable()
        #else
        self
        #endif
    }

    /// A sheet's size on the Mac, where a SwiftUI sheet is as small as its
    /// content allows: the paywall and New board opened as cramped slivers.
    /// Elsewhere the system sizes sheets.
    @ViewBuilder
    func macSheetFrame(width: CGFloat = 520, height: CGFloat = 620) -> some View {
        #if os(macOS)
        frame(minWidth: 460, idealWidth: width, minHeight: 480, idealHeight: height)
        #else
        self
        #endif
    }

    /// Escape for a close button on the Mac and iPad keyboards. Not on tvOS,
    /// which has no keyboard shortcuts (its Menu button already goes back).
    @ViewBuilder
    func escapeCloses() -> some View {
        #if os(tvOS)
        self
        #else
        keyboardShortcut(.cancelAction)
        #endif
    }

    /// A control in a Vision Pro toolbar. The app's tint fills a glass
    /// ornament's menu button, and the icon drew in the same colour, a blank
    /// pill; there the system's own colours. Elsewhere the app tint is right.
    @ViewBuilder
    func ornamentTint() -> some View {
        #if os(visionOS)
        tint(nil)
        #else
        self
        #endif
    }

    /// A button in a list. tvOS lifts a focused row onto a white plate, and
    /// the chart's own text colours (pale by night) vanish on it; there the
    /// row draws its own focus instead. Elsewhere the system row is right.
    @ViewBuilder
    func listRowButton() -> some View {
        #if os(tvOS)
        buttonStyle(.tile)
        #else
        self
        #endif
    }
}

/// The trailing toolbar slot: the navigation bar's on iPhone, iPad and
/// Vision Pro; the window toolbar's on the Mac.
extension ToolbarItemPlacement {
    static var barTrailing: ToolbarItemPlacement {
        #if os(macOS)
        .primaryAction
        #elseif os(tvOS)
        .automatic
        #else
        .topBarTrailing
        #endif
    }
}

private struct FocusLift: ViewModifier {
    func body(content: Content) -> some View {
        #if os(tvOS)
        Lifted(content: content)
        #elseif os(visionOS)
        content
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12, style: .continuous))
            .hoverEffect(.highlight)
        #else
        content
        #endif
    }

    #if os(tvOS)
    private struct Lifted: View {
        let content: Content
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            content
                // A plate behind, for text-only rows: brightening paper text
                // on paper changes nothing.
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.sea.opacity(isFocused ? 0.14 : 0))
                        .padding(-8)
                )
                .brightness(isFocused ? 0.06 : 0)
                .shadow(color: .black.opacity(isFocused ? 0.35 : 0),
                        radius: isFocused ? 16 : 0, y: isFocused ? 8 : 0)
                .scaleEffect(isFocused ? 1.03 : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
    #endif
}

/// `.plain` with a focus effect on tvOS and a gaze highlight on visionOS. Use
/// it where `.plain` was: cards and rows that draw their own background.
struct TileButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
            .focusLift()
    }
}

#if os(iOS)
/// On iPhone and iPad `.tile` *is* `.plain`, which these buttons were before
/// the other platforms arrived: the same pressed and disabled look, so the
/// port changes nothing there.
extension PrimitiveButtonStyle where Self == PlainButtonStyle {
    static var tile: PlainButtonStyle { .plain }
}
#else
extension ButtonStyle where Self == TileButtonStyle {
    static var tile: TileButtonStyle { TileButtonStyle() }
}
#endif

/// Sizes that change with the distance to the screen.
nonisolated enum Metrics {
    #if os(tvOS)
    /// Clock and counts in the game header, read from the sofa.
    static let headerNumber: CGFloat = 34
    static let isTelevision = true
    /// Fixed sizes (numbers in lists) grow by this on a television, which
    /// has no Dynamic Type to grow them.
    static let typeScale: CGFloat = 1.75
    #elseif os(visionOS)
    static let headerNumber: CGFloat = 22
    static let isTelevision = false
    static let typeScale: CGFloat = 1
    #else
    static let headerNumber: CGFloat = 17
    static let isTelevision = false
    static let typeScale: CGFloat = 1
    #endif

    /// The smallest control: Apple's 60pt for look-and-pinch on Vision Pro,
    /// 44pt elsewhere.
    #if os(visionOS)
    static let minTarget: CGFloat = 60
    #else
    static let minTarget: CGFloat = 44
    #endif

    /// A fixed size, grown on a television.
    static func scaled(_ size: CGFloat) -> CGFloat { size * typeScale }
}

/// A game tool that cannot act now (Undo with nothing to undo). `textSoft`
/// on paper; on Vision Pro's glass the system dims a disabled control again,
/// and textSoft under that all but vanished, so the full text colour there.
nonisolated enum ToolColour {
    #if os(visionOS)
    static var disabled: Color { Theme.text }
    #else
    static var disabled: Color { Theme.textSoft }
    #endif
}

/// How the player marks a cell, for the rules chapter's first card: a finger
/// (iPhone, iPad, a pinch on Vision Pro), a pointer, or a remote's Select.
nonisolated enum BoardInput {
    case touch, pointer, remote

    #if os(tvOS)
    static let current = BoardInput.remote
    #elseif os(macOS)
    static let current = BoardInput.pointer
    #else
    static let current = BoardInput.touch
    #endif
}

/// The verb for pressing a control, in the hint card's instructions: there
/// is nothing to tap on a television, and on a Mac you click.
nonisolated enum InputVerb {
    #if os(tvOS)
    static let press = "Press"
    #elseif os(macOS)
    static let press = "Click"
    #else
    static let press = "Tap"
    #endif
}

/// Whether VoiceOver is speaking, on every platform (UIKit and AppKit ask
/// differently).
@MainActor
enum VoiceOver {
    static var isRunning: Bool {
        #if os(macOS)
        NSWorkspace.shared.isVoiceOverEnabled
        #else
        UIAccessibility.isVoiceOverRunning
        #endif
    }
}
