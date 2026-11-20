import Foundation

enum ModulePrivacyManifest {
    static var text: String {
        guard let url = Bundle.module.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return text
    }
}
