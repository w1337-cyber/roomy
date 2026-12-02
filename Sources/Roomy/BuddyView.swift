import SwiftUI

enum Ink {
    static let bubble = Color(red: 0.10, green: 0.10, blue: 0.12)
    static let face = Color(red: 0.13, green: 0.11, blue: 0.12)
    static let soft = Color.white.opacity(0.62)
}

struct BuddyView: View {
    @ObservedObject var buddy: Buddy

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            Spacer(minLength: 0)
            Bubble { content }
                .transition(.scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity))
                .id(phaseKey)
            Face(mood: buddy.phase.isDone ? .happy : buddy.mood, busy: buddy.busy)
                .frame(width: 68, height: 68)
                .onTapGesture { buddy.phase == .hello ? buddy.scan() : buddy.reset() }
        }
        .padding(18)
        .frame(width: 380, height: 480, alignment: .bottomTrailing)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: phaseKey)
    }

    private var phaseKey: String { "\(buddy.phase)" }

    @ViewBuilder private var content: some View {
        switch buddy.phase {
        case .hello:
            Line(buddy.mood == .tight ? "Space is getting tight." : "Hi. Want me to make some room?")
            Sub("\(formatBytes(buddy.free)) free of \(formatBytes(buddy.total)).")
            Buttons { Pill("Check", action: buddy.scan); Pill("Later", primary: false, action: buddy.hide) }

        case .scanning:
            Line("Looking around…")

        case .found:
            Line("I can clear \(formatBytes(buddy.selectedBytes)).")
            Sub(buddy.selectedHasPersonal ? "Caches are deleted. Old installers go to the Trash." : "Only caches. They come back by themselves when needed.")
            Buttons {
                Pill("Clear it", action: buddy.clean)
                Pill("Show me", primary: false) { buddy.phase = .list }
            }

        case .list:
            Line("Pick what goes.")
            VStack(spacing: 6) {
                ForEach(buddy.categories) { c in
                    Row(category: c) { buddy.toggle(c.id) }
                }
            }
            Buttons {
                Pill("Clear \(formatBytes(buddy.selectedBytes))", action: buddy.clean).disabled(buddy.selectedBytes == 0)
                    .opacity(buddy.selectedBytes == 0 ? 0.4 : 1)
                Pill("Back", primary: false) { buddy.phase = .found }
            }

        case .cleaning:
            Line("Clearing…")

        case .nothing:
            Line("All tidy. Nothing to clear.")
            Buttons { Pill("Nice", action: buddy.hide) }

        case let .done(deleted, trashed, skipped):
            if deleted > 0 { Line("Done. Cleared \(formatBytes(deleted)).") }
            else if trashed > 0 { Line("Done.") }
            else { Line("Nothing could be cleared this time.") }
            if trashed > 0 { Sub("\(formatBytes(trashed)) of installers are in the Trash. Empty it when you're sure.") }
            if skipped > 0 { Sub("\(skipped) \(skipped == 1 ? "item" : "items") could not be cleared fully.") }
            Buttons { Pill("Thanks", action: buddy.hide) }
        }
    }
}

extension Buddy.Phase {
    var isDone: Bool { if case .done = self { return true }; return false }
}

// MARK: Pieces

struct Bubble<C: View>: View {
    @ViewBuilder let content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: 300, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Ink.bubble))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08)))
            .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
    }
}

struct Line: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white) }
}

struct Sub: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
    }
}

struct Buttons<C: View>: View {
    @ViewBuilder let content: C
    var body: some View { HStack(spacing: 8) { content }.padding(.top, 4) }
}

/// Custom button, never the system one.
struct Pill: View {
    let title: String
    var primary = true
    let action: () -> Void
    @State private var hover = false

    init(_ title: String, primary: Bool = true, action: @escaping () -> Void) {
        self.title = title; self.primary = primary; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(primary ? Ink.bubble : .white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(primary ? Color.white.opacity(hover ? 0.88 : 1) : Color.white.opacity(hover ? 0.18 : 0.10)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct Row: View {
    let category: Category
    let toggle: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5).fill(category.selected ? Color.white : Color.white.opacity(0.08))
                    RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.3))
                    if category.selected {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Ink.bubble)
                    }
                }
                .frame(width: 16, height: 16).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text(category.detail).font(.system(size: 11.5)).foregroundStyle(Ink.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(formatBytes(category.bytes)).font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(hover ? 0.07 : 0.03)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The character: a soft round face that breathes, blinks, looks around while it works,
/// and gets worried when the disk is nearly full.
struct Face: View {
    let mood: Mood
    let busy: Bool

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let breathe = 1 + 0.025 * sin(t * 2.4)
            let blink = fmod(t, 4.3) < 0.12
            let look = busy ? CGFloat(sin(t * 3.2)) * 4 : 0

            ZStack {
                Circle()
                    .fill(LinearGradient(colors: mood.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.35), .clear],
                                                          startPoint: .top, endPoint: .center)).padding(6))
                    .shadow(color: mood.colors[1].opacity(0.45), radius: 14, y: 6)
                HStack(spacing: 13) { eye(blink); eye(blink) }
                    .offset(x: look, y: -5)
                Mouth(curve: mood.smile)
                    .stroke(Ink.face, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                    .frame(width: 16, height: 7)
                    .offset(x: look * 0.5, y: 12)
            }
            .scaleEffect(breathe)
        }
        .contentShape(Circle())
    }

    private func eye(_ closed: Bool) -> some View {
        Capsule().fill(Ink.face).frame(width: 7, height: closed ? 1.6 : 11)
    }
}

struct Mouth: Shape {
    let curve: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.midY), control: CGPoint(x: r.midX, y: r.midY + curve * r.height))
        return p
    }
}
