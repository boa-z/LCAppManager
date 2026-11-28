import LCManagerKit
import SwiftUI

struct ContainerDefaultsRow: View {
    typealias Row = HostContainerDefaultsPage.Row

    let row: Row
    let save: (Row.Value) -> Void
    @State private var text: String
    @State private var slider: Double

    init(row: Row, save: @escaping (Row.Value) -> Void) {
        self.row = row
        self.save = save
        _text = State(initialValue: row.current?.text ?? row.fallback?.text ?? "")
        let lower = row.minimum ?? 0
        let upper = row.maximum ?? 1
        _slider = State(initialValue: min(upper, max(lower, row.current?.numericValue ?? row.fallback?.numericValue ?? lower)))
    }

    var body: some View {
        switch row.type {
        case .titleValue:
            HStack {
                Text(row.title)
                Spacer()
                Text(row.displayValue).foregroundStyle(.secondary)
            }
        case .text:
            HStack {
                Text(row.title).accessibilityHidden(true)
                Spacer()
                TextField("", text: $text)
                    .accessibilityLabel(row.title)
                    .multilineTextAlignment(.trailing)
                    .onSubmit { save(.string(text)) }
            }
        case .toggle:
            if let trueValue = row.trueValue, let falseValue = row.falseValue {
                Toggle(row.title, isOn: Binding(
                    get: { row.value == trueValue },
                    set: { save($0 ? trueValue : falseValue) }
                ))
            }
        case .slider:
            if let lower = row.minimum, let upper = row.maximum, lower < upper {
                Slider(value: $slider, in: lower...upper) { isEditing in
                    if !isEditing { save(.number(slider)) }
                } label: {
                    Text(row.title)
                }
                .labelsHidden()
            }
        case .multiValue, .radioGroup:
            if let values = row.values, let titles = row.titles, values.count == titles.count, let fallback = row.fallback {
                Picker(row.title, selection: Binding(
                    get: { row.value ?? fallback },
                    set: save
                )) {
                    if let value = row.value, !values.contains(value) {
                        Text(value.text ?? row.displayValue).tag(value)
                    }
                    ForEach(values.indices, id: \.self) { index in
                        Text(titles[index]).tag(values[index])
                    }
                }
            }
        case .child, .group:
            EmptyView()
        }
    }
}
