import SwiftUI

struct LaunchLoaderView: View {
    let host: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .ignoresSafeArea()

            Image("LaunchLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 112, height: 112)
                .clipShape(.rect(cornerRadius: 24))
                .accessibilityHidden(true)

            VStack(spacing: 12) {
                Text("macronx")
                    .font(.title2.weight(.bold))
                    .tracking(0.5)
                    .foregroundStyle(.white)

                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.cyan)
                    Text("Connecting to \(host)…")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 24)
            }
            .offset(y: 108)
            .opacity(hasAppeared ? 1 : 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Loading macronx. Connecting to \(host).")
        .onAppear {
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.easeOut(duration: 0.22)) {
                    hasAppeared = true
                }
            }
        }
    }
}

#Preview {
    LaunchLoaderView(host: "localhost:3000")
}
