import CoreText
import Foundation
import SwiftUI

@MainActor
final class FontStore: ObservableObject {
    @Published var lastError: String?
    let themeStore: ThemeStore

    init(themeStore: ThemeStore) {
        self.themeStore = themeStore
        SharedFontRegistrar.registerFontsFromAppGroup()
    }

    func importFont(from url: URL) {
        lastError = nil
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard ["ttf", "otf"].contains(url.pathExtension.lowercased()) else {
            lastError = "只支持 .ttf 和 .otf 字体文件"
            return
        }

        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] ?? []
        guard let descriptor = descriptors.first,
              let familyName = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String else {
            lastError = "字体文件无效或无法读取字体名称"
            return
        }

        let fileManager = FileManager.default
        guard let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: SharedFontRegistrar.appGroupID) else {
            lastError = "无法访问字体共享目录"
            return
        }
        let fontsDirectory = container.appendingPathComponent("Fonts", isDirectory: true)
        do {
            try fileManager.createDirectory(at: fontsDirectory, withIntermediateDirectories: true)
            let destination = fontsDirectory.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
            if fileManager.fileExists(atPath: destination.path) { try fileManager.removeItem(at: destination) }
            try fileManager.copyItem(at: url, to: destination)
            guard SharedFontRegistrar.register(fontURL: destination) else {
                try? fileManager.removeItem(at: destination)
                lastError = "字体注册失败，请换一个有效文件"
                return
            }
            let record = CustomFontRecord(id: UUID(), familyName: familyName, fileName: url.lastPathComponent, filePath: destination.path, importedAt: .now)
            themeStore.fontRecords.append(record)
        } catch {
            lastError = "导入失败：\(error.localizedDescription)"
        }
    }
}
