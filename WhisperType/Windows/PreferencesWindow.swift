import SwiftUI

struct PreferencesWindow: View {
    enum Tab {
        case general
        case handsFree
        case model
        case paragraphs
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

            HandsFreePreferencesView()
                .tabItem {
                    Label("Hands-Free", systemImage: "waveform")
                }
                .tag(Tab.handsFree)

            ModelPreferencesView()
                .tabItem {
                    Label("Model", image: "model")
                }
                .tag(Tab.model)

            ParagraphsPreferencesView()
                .tabItem {
                    Label("Paragraphs", image: "paragraphs")
                }
                .tag(Tab.paragraphs)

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
        .frame(width: 540, height: 440)
    }
}
