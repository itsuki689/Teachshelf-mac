import SwiftUI

/// Keep the title readable, then let the location use the card's remaining height.
struct ScheduleWeekCardText: View {
    let title: String
    let detail: String
    let isCompleted: Bool
    let size: CGSize

    var body: some View {
        let compact = size.height < 24
        let verticalInset: CGFloat = compact ? 0 : 5
        let showsDetails = size.height >= 48
        let titleLines = max(1, min(4, Int((size.height - verticalInset * 2 - (showsDetails ? 16 : 0)) / 16)))
        VStack(alignment: .leading, spacing: 2) {
            if size.height >= 12 {
                Text(title).font(.system(size: compact ? 10 : (size.width < 46 ? 11 : 13), weight: .semibold))
                    .lineLimit(titleLines).strikethrough(isCompleted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsDetails {
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 5).padding(.vertical, verticalInset)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }
}
