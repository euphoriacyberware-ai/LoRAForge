import SwiftUI

/// The queue button (while work is queued or running) and the Draw Things connection toggle,
/// set apart by a fixed spacer. They belong at the trailing end of the toolbar.
///
/// macOS orders toolbar items by how deeply the declaring view is nested, outer first,
/// whatever their placement. A view that declares toolbar items of its own must therefore
/// declare these after them itself; ContentView declares them for every other view.
struct GenerationToolbarItems: ToolbarContent {
    let generation: GenerationService
    @Binding var showingQueue: Bool

    var body: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.fixed)
        }

        ToolbarItemGroup(placement: .automatic) {
            if generation.pendingCount > 0 || generation.isProcessing {
                Button { showingQueue.toggle() } label: {
                    Label("Queue", systemImage: "hourglass")
                }
                .badge(generation.pendingCount + (generation.isProcessing ? 1 : 0))
                .popover(isPresented: $showingQueue) {
                    QueueManagerView()
                }
            }

            Button {
                if generation.isConnected {
                    generation.disconnect()
                } else {
                    generation.connect()
                }
            } label: {
                Label(
                    generation.isConnected ? "Connected" : "Connect",
                    systemImage: generation.isConnected ? "bolt.fill" : "bolt.slash"
                )
            }
            .labelStyle(.iconOnly)
            .help(generation.isConnected
                  ? "Connected to Draw Things — click to disconnect"
                  : "Connect to Draw Things at \(generation.serverAddress)")
            .foregroundStyle(generation.isConnected ? .green : .secondary)
        }
    }
}
