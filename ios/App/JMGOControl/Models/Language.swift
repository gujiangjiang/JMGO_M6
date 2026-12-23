import Foundation

enum Language {
    static var current: String {
        let choice = UserDefaults.standard.string(forKey: "language")
        if choice == "zh" || choice == "en" { return choice ?? "en" }
        return Locale.preferredLanguages.first?.hasPrefix("zh") == true ? "zh" : "en"
    }

    static let messages: [String: [String: String]] = {
        guard let url = Bundle.main.url(forResource: "messages", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: [String: String]].self, from: data) else {
            assertionFailure("Missing messages.json")
            return [:]
        }
        return table
    }()
}

/// 两端使用同样的 %1$s / %2$d 位置参数。替换时不重新解析设备名等外部文本。
func L(_ key: String, _ args: Any...) -> String {
    guard let message = Language.messages[key]?[Language.current] else { return key }
    guard !args.isEmpty else { return message }
    var result = message
    for match in message.matches(of: #/%([0-9]+)\$[sd]/#).reversed() {
        guard let index = Int(match.output.1), args.indices.contains(index - 1) else { continue }
        result.replaceSubrange(match.range, with: String(describing: args[index - 1]))
    }
    return result
}
