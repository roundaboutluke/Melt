//
//  IceSlider.swift
//  Ice
//

import SwiftUI

struct IceSlider<Value: BinaryFloatingPoint, ValueLabel: View>: View where Value.Stride: BinaryFloatingPoint {
    @Binding private var value: Value

    private let bounds: ClosedRange<Value>
    private let step: Value?
    private let valueLabel: ValueLabel

    init(
        value: Binding<Value>,
        in bounds: ClosedRange<Value>,
        step: Value? = nil,
        @ViewBuilder valueLabel: () -> ValueLabel
    ) {
        self._value = value
        self.bounds = bounds
        self.step = step
        self.valueLabel = valueLabel()
    }

    init(
        _ valueLabelKey: LocalizedStringKey,
        value: Binding<Value>,
        in bounds: ClosedRange<Value>,
        step: Value? = nil
    ) where ValueLabel == Text {
        self._value = value
        self.bounds = bounds
        self.step = step
        self.valueLabel = Text(valueLabelKey)
    }

    var body: some View {
        HStack {
            if let step {
                // Passing the step to the slider would draw tick marks.
                Slider(value: Binding {
                    value
                } set: { newValue in
                    value = ((newValue / step).rounded() * step).clamped(to: bounds)
                }, in: bounds)
            } else {
                Slider(value: $value, in: bounds)
            }
            valueLabel
                .monospacedDigit()
                .frame(width: 80, alignment: .trailing)
        }
        .labelsHidden()
    }
}
