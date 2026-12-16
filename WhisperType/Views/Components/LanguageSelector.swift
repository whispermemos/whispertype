import SwiftUI

struct LanguageSelector: View {
    @AppStorage(UserDefaultsKeys.selectedLanguageCode) private var selectedLanguageCode = "auto"

    private var language: String {
        LocalCohere.supportedLanguage(selectedLanguageCode)
    }

    var body: some View {
        VStack(alignment: .leading) {
            Picker("Language", selection: Binding(get: { language }, set: { selectedLanguageCode = $0 })) {
                Text("Autodetect").tag("auto")
                ForEach(LocalCohere.languages, id: \.self) { code in
                    Text(Locale.current.localizedString(forLanguageCode: code) ?? code).tag(code)
                }
            }
            .labelsHidden()

            if language != selectedLanguageCode {
                Text("Your previous language is unavailable. Nano will detect a supported language.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
