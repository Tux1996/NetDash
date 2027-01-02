import SwiftUI
import NetDashCore

/// The large clock, one view per character, so a digit that changes can roll: the old one leaves
/// upwards as the new one comes in from below. Widgets play this between timeline entries.
struct ClockDigits: View {
    let time: String
    let theme: Theme
    /// Dot spacing in points, after the widget's scaling.
    let step: Double

    var body: some View {
        // Keyed from the right, so 9:59 to 10:00 keeps each minute digit in place.
        let characters = Array(time.reversed().enumerated()).reversed()
        HStack(spacing: step) {
            ForEach(characters, id: \.offset) { _, ch in
                ZStack {
                    Glyph(character: ch, theme: theme, step: step)
                        .id(ch)
                        .transition(.push(from: .bottom))
                }
                .clipped()
                .animation(.easeInOut(duration: 0.8), value: ch)
            }
        }
    }

    private struct Glyph: View {
        let character: Character
        let theme: Theme
        let step: Double

        var body: some View {
            Canvas { ctx, _ in
                Pen(ctx: ctx, t: theme).text(String(character), 0, 0, step, 0.8, theme.fg)
            }
            .frame(width: DotFont.width(String(character), step: step), height: step * 7)
        }
    }
}
