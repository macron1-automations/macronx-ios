import SwiftUI

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = MacronXStore()

    var body: some View {
        ZStack {
            RootSplitView()
                .environment(store)
                .opacity(store.isBootstrapping ? 0 : 1)
                .allowsHitTesting(!store.isBootstrapping)
                .accessibilityHidden(store.isBootstrapping)

            if store.isBootstrapping {
                LaunchLoaderView(host: EndpointConfig.displayHost(for: store.baseURL))
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.28), value: store.isBootstrapping)
        .task {
            await store.bootstrapIfNeeded()
        }
    }
}

#Preview {
    ContentView()
}
