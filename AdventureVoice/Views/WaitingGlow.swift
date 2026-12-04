import SwiftUI

/// The glow on what the table is waiting on this player for (WaitingCue): an orange outline that slowly
/// brightens and fades, and a "Waiting on you" badge. It goes the moment they act. Still with Reduce Motion.
struct WaitingGlow: ViewModifier {
    let active: Bool
    var cornerRadius: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(Color.orange, lineWidth: 2)
                        .shadow(color: .orange.opacity(bright ? 0.6 : 0.2), radius: bright ? 8 : 3)
                        .opacity(bright ? 1 : 0.6)
                        .allowsHitTesting(false)
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { bright = true }
                        }
                        .onDisappear { bright = false }
                }
            }
            .overlay(alignment: .topTrailing) {
                if active {
                    Text(WaitingCue.badge)
                        .font(.caption2.bold())
                        .oneLine()
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.orange, in: Capsule())
                        .foregroundStyle(.white)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // a tag, kept small so it never covers the title
                        .alignmentGuide(.top) { $0[.bottom] - 9 }     // sits on the outline, inside the card's padding
                        .padding(.trailing, 10)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: active)
    }
}

extension View {
    func waitingGlow(_ active: Bool, cornerRadius: CGFloat = 12) -> some View {
        modifier(WaitingGlow(active: active, cornerRadius: cornerRadius))
    }
}
