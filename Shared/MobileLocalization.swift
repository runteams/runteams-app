import Foundation
import Observation

@Observable
final class MobileLocalization {
    enum Choice: String, CaseIterable, Identifiable {
        case followDevice, english, simplifiedChinese

        var id: String { rawValue }

        var title: String {
            switch self {
            case .followDevice: MobileLocalization.text("settings.language.followDevice", "跟随系统")
            case .english: MobileLocalization.text("settings.language.english", "English")
            case .simplifiedChinese: MobileLocalization.text("settings.language.simplifiedChinese", "简体中文")
            }
        }
    }

    static let shared = MobileLocalization()
    private static let preferenceKey = "RunTeamsInterfaceLanguage"

    var choice: Choice {
        get {
            access(keyPath: \.choice)
            return UserDefaults.standard.string(forKey: Self.preferenceKey)
                .flatMap(Choice.init(rawValue:)) ?? .followDevice
        }
        set {
            withMutation(keyPath: \.choice) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.preferenceKey)
            }
        }
    }

    static func language(_ choice: Choice, preferredLanguages: [String]) -> String {
        switch choice {
        case .english: return "en"
        case .simplifiedChinese: return "zh-Hans"
        case .followDevice:
            for identifier in preferredLanguages {
                let code = Locale(identifier: identifier).language.languageCode?.identifier
                if code == "en" { return "en" }
                if code == "zh" { return "zh-Hans" }
            }
            return "en"
        }
    }

    static var locale: Locale {
        Locale(identifier: language(shared.choice, preferredLanguages: Locale.preferredLanguages))
    }

    static func text(_ key: String, _ fallback: String, _ arguments: CVarArg...) -> String {
        string(key, fallback, table: nil, arguments: arguments)
    }

    static func live(_ key: String, _ fallback: String, _ arguments: CVarArg...) -> String {
        string(key, fallback, table: "LiveActivityLocalizable", arguments: arguments)
    }

    private static func string(_ key: String, _ fallback: String, table: String?, arguments: [CVarArg]) -> String {
        let locale = locale
        let bundle = Bundle.main.path(forResource: locale.identifier, ofType: "lproj").flatMap(Bundle.init(path:))
        let value = bundle?.localizedString(forKey: key, value: fallback, table: table) ?? fallback
        return arguments.isEmpty ? value : String(format: value, locale: locale, arguments: arguments)
    }
}

struct MobileNotice: LocalizedError, Equatable {
    let key: String
    let fallback: String

    init(_ key: String, _ fallback: String) {
        self.key = key
        self.fallback = fallback
    }

    var errorDescription: String? { MobileLocalization.text(key, fallback) }
}
