import SwiftUI

/// The last row: images renamed before, left out of the batch. They can be named again, or have
/// their original names put back. When nothing is new, it's the whole list.
struct PreviousRow: View {
    let images: [URL]
    let alone: Bool   // nothing new beside it
    let restore: () -> Void
    let renameAgain: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {   // a small stack of them
                ForEach(Array(images.prefix(3).enumerated().reversed()), id: \.offset) { i, url in
                    Thumbnail(url: url, size: 32)
                        .overlay { RoundedRectangle(cornerRadius: 5.6).strokeBorder(.background.opacity(0.6), lineWidth: 1) }
                        .rotationEffect(.degrees(Double(i) * 5 - 5))
                        .offset(x: CGFloat(i) * 3)
                }
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(images.count) previously renamed")
                    .font(.body.weight(.medium))
                Text(alone ? "Nothing new to name" : "Left out of this batch")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Button(one ? "Restore Name" : "Restore Names", action: restore)
                .help(one ? "Review its original name, then put it back" : "Review their original names, then put them back")
            Button("Rename Again", action: renameAgain)
                .help(one ? "Name it again" : "Name them again")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)   // even all round: it's its own box, not lined up with the rows
        .background {   // dashed like the drop zone: outside the batch
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
        }
        .padding(.vertical, 6)
    }

    private var one: Bool { images.count == 1 }
}
