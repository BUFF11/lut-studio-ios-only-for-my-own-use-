import SwiftUI

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var defaultValue: Double = 0.0
    var formatString: String = "%.2f"
    var isPercent: Bool = false

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(formattedValue)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(abs(value - defaultValue) > 0.005 ? Color.accentColor : .secondary)
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }
            }
            Slider(value: $value, in: range)
                .tint(Color.accentColor)
        }
        .padding(.vertical, 2)
    }

    private var formattedValue: String {
        if isPercent {
            return "\(Int((value * 100).rounded()))%"
        }
        if abs(value) < 0.005 {
            return "0"
        }
        let prefix = value > 0 ? "+" : ""
        return prefix + String(format: formatString, value)
    }
}
