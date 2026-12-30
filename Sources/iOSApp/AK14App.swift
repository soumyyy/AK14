import Render
import SwiftUI

@main
struct AK14App: App {
    init() {
        if let support = try? StoryPipeline.applicationSupport() { ThemeUpdates.useSaved(in: support) }
    }

    var body: some Scene {
        WindowGroup {
            ImportReviewView()
                .preferredColorScheme(.dark)
                .background(AK14Palette.canvas.ignoresSafeArea())
                .task(priority: .utility) {
                    // New looks arrive here. A UI test must see the looks this build ships.
                    guard !ProcessInfo.processInfo.arguments.contains("--bundled-themes"), let support = try? StoryPipeline.applicationSupport(),
                          let url = ImportReviewModel.themesURL else { return }
                    await ThemeUpdates.refresh(from: url, savingTo: support)
                }
        }
    }
}
