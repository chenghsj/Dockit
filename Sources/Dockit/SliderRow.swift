import SwiftUI

/// A slider with its name in front of it and its value after it, which goes in steps.
struct SliderRow: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// What stands after it for the value it has.
    let text: String
    var textWidth: CGFloat = 48
    /// Told when the slider is taken hold of and when it is let go: see `DockModel.holdSlider`.
    var hold: (Bool) -> Void = { _ in }

    /// The step nearest to `value`, as the number that is written for it: 14 steps of 0.05 are 0.7, and not what
    /// comes of multiplying, which is a little more. So a slider that comes back to where it was changes nothing.
    static func snapped(_ value: Double, to step: Double) -> Double {
        (((value / step).rounded() * step) * 1e6).rounded() / 1e6
    }

    var body: some View {
        LabeledContent(name) {
            HStack {
                HeldSlider(hold: hold) { onEditingChanged in
                    Slider(value: Binding { value } set: { value = Self.snapped($0, to: step) }, in: range,
                           onEditingChanged: onEditingChanged)
                }
                .accessibilityLabel(name)
                Text(text).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: textWidth, alignment: .trailing)
            }
            .frame(width: settingsControlWidth)
        }
    }
}

/// A slider from one end of what it sets to the other, which are named at its ends. It shows no number.
struct SliderBetween: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let least: String
    let most: String
    var hold: (Bool) -> Void = { _ in }

    var body: some View {
        HeldSlider(hold: hold) { onEditingChanged in
            Slider(value: $value, in: range) {
                Text(name)
            } minimumValueLabel: {
                Text(least).font(.caption).foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text(most).font(.caption).foregroundStyle(.secondary)
            } onEditingChanged: {
                onEditingChanged($0)
            }
        }
        .labelsHidden()
        .frame(width: settingsControlWidth)
    }
}

/// Lets go of a slider that goes away while it is held, which then no longer tells.
private struct HeldSlider<Content: View>: View {
    let hold: (Bool) -> Void
    @ViewBuilder let slider: (@escaping (Bool) -> Void) -> Content
    @State private var isHeld = false

    var body: some View {
        slider { isHeld = $0; hold($0) }
            .onDisappear {
                guard isHeld else { return }
                isHeld = false
                hold(false)
            }
    }
}
