import CoreText
import Foundation

enum SharedFontRegistrar {
    static var appGroupID: String { AppGroup.id }

    @discardableResult
    static func register(fontURL: URL) -> Bool {
        var error: Unmanaged<CFError>?
        return CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, &error)
    }

    static func registerFontsFromAppGroup() {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else { return }
        let fontsURL = container.appendingPathComponent("Fonts", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: fontsURL, includingPropertiesForKeys: nil) else { return }
        for file in files where ["ttf", "otf"].contains(file.pathExtension.lowercased()) {
            _ = register(fontURL: file)
        }
    }
}
