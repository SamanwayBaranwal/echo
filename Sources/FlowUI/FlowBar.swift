import AppKit
import Combine
import SwiftUI

/// The pill at the bottom of the screen. It never takes focus from the app being typed into.
@MainActor final class FlowBarPanel {
    private final class Host<V: View>: NSHostingView<V> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    private let panel: NSPanel
    private var watch: AnyCancellable?

    init(model: AppModel) {
        panel = NSPanel(contentRect: .init(x: 0, y: 0, width: 380, height: 64),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = Host(rootView: FlowBar(model: model))
        place()
        panel.orderFrontRegardless()
        watch = model.$phase.removeDuplicates().sink { [weak self] _ in DispatchQueue.main.async { self?.place() } }
    }

    /// Bottom centre of the screen the pointer is on.
    private func place() {
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        panel.setFrameOrigin(.init(x: s.visibleFrame.midX - 190, y: s.visibleFrame.minY + 6))
    }
}

struct FlowBar: View {
    @ObservedObject var model: AppModel
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            content
                .foregroundStyle(.white)
                .background {
                    Capsule().fill(model.commandMode && model.phase == .recording ? Color.accent : Color(white: 0.32))
                    Capsule().inset(by: 1).fill(Color(white: 0.09))
                }
                .onHover { hover = $0 }
        }
        .frame(width: 380, height: 58)
        .animation(still ? nil : .easeOut(duration: 0.15), value: model.phase)
        .animation(still ? nil : .easeOut(duration: 0.15), value: hover)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle:
            if hover {
                Button { model.startHandsFree() } label: {
                    Text("Hold \(model.settings.hotkey.short) to dictate, or click").font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 14).frame(height: 30).contentShape(Capsule())
                }.buttonStyle(.plain)
            } else if model.settings.showIdleBar {
                Color.clear.frame(width: 44, height: 8)
            }
        case .recording:
            HStack(spacing: 10) {
                if model.handsFree { round("xmark", "Cancel", .white.opacity(0.18)) { model.cancel() } }
                if model.commandMode { Text("Command").font(.system(size: 12, weight: .medium)) }
                HStack(spacing: 3) {
                    ForEach(model.levels.indices, id: \.self) { i in
                        Capsule().frame(width: 3, height: 4 + CGFloat(model.levels[i]) * 18)
                    }
                }
                .frame(height: 24)
                .animation(still ? nil : .linear(duration: 0.06), value: model.levels)
                .accessibilityLabel("Listening")
                if model.handsFree { round("checkmark", "Finish", .accent) { model.finish() } }
            }
            .padding(.horizontal, model.handsFree ? 7 : 16).frame(height: 36)
        case .processing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).colorScheme(.dark)
                Text(model.commandMode ? "Editing" : "Writing").font(.system(size: 12, weight: .medium))
            }.padding(.horizontal, 14).frame(height: 36)
        case .message(let m):
            Text(m).font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 16).frame(height: 36)
        }
    }

    private func round(_ icon: String, _ label: String, _ fill: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).frame(width: 24, height: 24)
                .background(Circle().fill(fill)).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

extension Color { static let accent = Color(red: 0.05, green: 0.50, blue: 0.46) }
extension ShapeStyle where Self == Color { static var accent: Color { Color.accent } }
