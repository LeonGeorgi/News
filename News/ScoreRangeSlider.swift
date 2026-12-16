import SwiftUI

struct ScoreRange: Equatable {
    enum Handle: Equatable { case lower, upper }

    static let all = ScoreRange(0, 10)
    let lower: Int
    let upper: Int

    init(_ lower: Int, _ upper: Int) {
        self.lower = min(10, max(0, lower))
        self.upper = min(10, max(self.lower, upper))
    }

    var label: String {
        lower == upper ? "Score \(lower)" : "Score \(lower)–\(upper)"
    }

    func includes(_ score: Int?) -> Bool {
        guard let score else { return self == .all }
        return (lower...upper).contains(score)
    }

    func handle(start: CGFloat, target: Int) -> Handle? {
        // When both handles coincide, the first movement determines which one to pull out.
        if lower == upper {
            guard target != lower else { return nil }
            return target < lower ? .lower : .upper
        }
        return start <= CGFloat(lower + upper) / 2 ? .lower : .upper
    }

    func moving(_ handle: Handle, to value: Int) -> ScoreRange {
        switch handle {
        case .lower: ScoreRange(min(value, upper), upper)
        case .upper: ScoreRange(lower, max(value, lower))
        }
    }
}

struct ScoreRangeSlider: View {
    @Binding var selection: ScoreRange
    @State private var active: ScoreRange.Handle?

    var body: some View {
        GeometryReader { geometry in
            let step = max(1, (geometry.size.width - 40) / 10)
            let left = 20 + CGFloat(selection.lower) * step
            let right = 20 + CGFloat(selection.upper) * step

            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color(.systemFill))
                    .frame(width: 10 * step, height: 5)
                    .position(x: 20 + 5 * step, y: 22)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: right - left, height: 5)
                    .position(x: (left + right) / 2, y: 22)

                ForEach(0...10, id: \.self) { value in
                    let x = 20 + CGFloat(value) * step
                    let selected = selection.includes(value)
                    Circle()
                        .fill(selected ? Color.white.opacity(0.8) : Color.secondary.opacity(0.5))
                        .frame(width: 3, height: 3)
                        .position(x: x, y: 22)
                    Text("\(value)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                        .bold(value == selection.lower || value == selection.upper)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: step)
                        .position(x: x, y: 51)
                }

                if left == right {
                    thumb.overlay {
                        Image(systemName: "arrow.left.and.right")
                            .font(.caption.bold()).foregroundStyle(Color.accentColor)
                    }
                    .position(x: left, y: 22)
                } else {
                    thumb.position(x: left, y: 22)
                    thumb.position(x: right, y: 22)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let start = (drag.startLocation.x - 20) / step
                    let target = Int(((drag.location.x - 20) / step).rounded())
                    guard let handle = active ?? selection.handle(start: start, target: target) else { return }
                    active = handle
                    let updated = selection.moving(handle, to: target)
                    if updated != selection { selection = updated }
                }
                .onEnded { _ in active = nil })
        }
        .frame(height: 64)
        .environment(\.layoutDirection, .leftToRight)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityRepresentation {
            Slider(value: binding(for: .lower), in: 0...10, step: 1) { Text("Mindestscore") }
                .accessibilityValue("\(selection.lower) von 10")
            Slider(value: binding(for: .upper), in: 0...10, step: 1) { Text("Höchstscore") }
                .accessibilityValue("\(selection.upper) von 10")
        }
    }

    private var thumb: some View {
        Circle()
            .fill(.white)
            .overlay { Circle().strokeBorder(.black.opacity(0.1)) }
            .frame(width: 28, height: 28)
            .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
    }

    private func binding(for handle: ScoreRange.Handle) -> Binding<Double> {
        Binding(
            get: { Double(handle == .lower ? selection.lower : selection.upper) },
            set: { selection = selection.moving(handle, to: Int($0.rounded())) }
        )
    }
}
