import LCManagerKit
import SwiftUI

struct StorageSummaryView: View {
    let report: HostStorageReport

    private var categories: [HostStorageReport.Category] {
        HostStorageReport.Category.allCases.filter { report.categories[$0, default: 0] > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ByteCountFormatter.string(fromByteCount: report.totalBytes, countStyle: .file))
                .font(.title2.weight(.semibold))
                .accessibilityIdentifier("host-storage-total")
            if report.totalBytes > 0 {
                GeometryReader { geometry in
                    let width = max(0, geometry.size.width - 2 * CGFloat(categories.count - 1))
                    HStack(spacing: 2) {
                        ForEach(categories, id: \.self) { category in
                            color(category)
                                .frame(width: width * CGFloat(report.categories[category, default: 0]) / CGFloat(report.totalBytes))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .frame(height: 8)
                .accessibilityHidden(true)
            }
            ForEach(categories, id: \.self) { category in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle()
                        .fill(color(category))
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(title(category))
                    Spacer(minLength: 8)
                    Text(ByteCountFormatter.string(fromByteCount: report.categories[category, default: 0], countStyle: .file))
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 2)
    }

    private func title(_ category: HostStorageReport.Category) -> LocalizedStringKey {
        switch category {
        case .bundles: "App Bundles"
        case .containers: "Containers"
        case .temporary: "Temporary Files"
        case .appGroup: "App Group Data"
        case .tweaks: "Tweaks"
        case .other: "Other"
        }
    }

    private func color(_ category: HostStorageReport.Category) -> Color {
        switch category {
        case .bundles: .blue
        case .containers: .green
        case .temporary: .orange
        case .appGroup: .purple
        case .tweaks: .pink
        case .other: .gray
        }
    }
}
