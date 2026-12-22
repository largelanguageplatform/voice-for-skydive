import SwiftUI

extension Color {
    static let pill = Color(red: 0.067, green: 0.071, blue: 0.078), cream = Color(red: 0.937, green: 0.902, blue: 0.831)
}

// The floating pill. It never takes the keyboard from the app in front.
final class WidgetPanel: NSPanel {
    init(_ view: WidgetView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = FirstClickView(rootView: view)
        setContentSize(contentView!.fittingSize)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        hasShadow = false
        if !setFrameUsingName("widget"), let screen = NSScreen.main?.visibleFrame {
            setFrameOrigin(NSPoint(x: screen.maxX - frame.width - 12, y: screen.maxY - frame.height - 12))
        }
        setFrameAutosaveName("widget")
    }

    private final class FirstClickView: NSHostingView<WidgetView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

struct WidgetView: View {
    @ObservedObject var reader: Reader
    let toggle: () -> Void, openSetup: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).symbolEffect(.variableColor.iterative, isActive: reader.state == .speaking).frame(width: 18)
            Text(label).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Button("Repeat", systemImage: "arrow.counterclockwise", action: reader.repeatLast)
                .disabled(reader.state == .off || reader.last == nil).help("Say the last thing again")
            Button("Setup", systemImage: "gearshape", action: openSetup).help("Setup")
            Button(reader.state == .off ? "Start" : "Stop", systemImage: reader.state == .off ? "play.fill" : "stop.fill", action: toggle)
                .foregroundStyle(Color.pill).frame(width: 30, height: 30).background(Color.cream, in: .circle)
                .help("\(reader.state == .off ? "Start" : "Stop") (\(Shortcut.label))")
        }
        .labelStyle(.iconOnly).buttonStyle(.plain)
        .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.cream)
        .padding(.leading, 14).padding(.trailing, 5)
        .frame(width: 290, height: 40)
        .background(Color.pill, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.cream.opacity(0.25)))
        .gesture(WindowDragGesture())
    }

    private var label: String {
        switch reader.state {
        case .off: "Llynx is off"
        case .waiting: "Waiting for Skydive"
        case .speaking: "Speaking"
        case .paused: "Go ahead, I’m quiet"
        case .problem: "Problem: open Setup"
        }
    }
    private var icon: String {
        switch reader.state {
        case .off: "moon.zzz"
        case .waiting: "ellipsis"
        case .speaking: "waveform"
        case .paused: "ear"
        case .problem: "exclamationmark.triangle"
        }
    }
}
