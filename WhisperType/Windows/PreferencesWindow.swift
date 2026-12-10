import SwiftUI

struct PreferencesWindow: View {
    enum Tab {
        case general
        case model
        case paragraphs
        case spelling
        case history
        case updates
    }

    @State private var selectedTab: Tab = .general

    var body: some View {
        TabView(selection: $selectedTab) {
            GeneralPreferencesView()
                .tabItem {
                    Label("General", image: "general")
                }
                .tag(Tab.general)

            ApiKeyPreferencesView()
                .tabItem {
                    Label("Model", image: "model")
                }
                .tag(Tab.model)

            ParagraphsPreferencesView()
                .tabItem {
                    Label("Paragraphs", image: "paragraphs")
                }
                .tag(Tab.paragraphs)

            SpellingPreferencesView()
                .tabItem {
                    Label("Spelling", image: "spelling")
                }
                .tag(Tab.spelling)

            HistoryPreferencesView()
                .tabItem {
                    Label("History", image: "history")
                }
                .tag(Tab.history)

            UpdatesPreferencesView(updates: globalUpdateManager)
                .tabItem {
                    Label("Updates", image: "updates")
                }
                .tag(Tab.updates)
        }
        .frame(width: 460, height: 420)
    }
}
