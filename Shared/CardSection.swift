import SwiftUI

#if os(iOS)
/// Concentric grouped card (better-ui rule: outer radius = inner radius + padding).
/// Card radius 19 = row padding 12 + icon radius 7.
/// Card margin 16 aligns with the large navigation title;
/// section header sits at 16 + 12 = 28, aligned with the icon edge.
struct CardSection<Content: View>: View {
    var header: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let header {
                Text(header)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 12)
            }
            VStack(spacing: 0) {
                content
            }
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 19))
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 12)
                    .padding(.trailing, 12)
            }
        }
        .padding(.horizontal, 16)
    }
}

extension View {
    /// Row inside a CardSection: 12pt inner padding (concentric with the
    /// 19pt card radius and 7pt icon radius), hairline separator inset to
    /// the text edge.
    func cardRow(separator: Bool = true, separatorLeading: CGFloat = 51) -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if separator {
                    Divider()
                        .padding(.leading, separatorLeading)
                }
            }
    }
}
#endif
