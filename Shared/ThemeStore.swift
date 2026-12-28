import CoreText
import Foundation
import SwiftUI

struct CustomFontRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let familyName: String
    let fileName: String
    let filePath: String
    let importedAt: Date
}

@MainActor
final class ThemeStore: ObservableObject {
    @Published var selectedThemeID: String { didSet { save() } }
    @Published var appearanceMode: AppearanceMode { didSet { save() } }
    @Published var backgroundMode: BackgroundMode { didSet { save() } }
    @Published var customPrimaryHex: String? { didSet { save() } }
    @Published var lyricAnimationStyle: LyricAnimationStyle { didSet { save() } }
    @Published var animationStrength: Double { didSet { save() } }
    @Published var lyricFontName: String? { didSet { save() } }
    @Published var interfaceFontName: String? { didSet { save() } }
    @Published var fontRecords: [CustomFontRecord] { didSet { save() } }
    @Published var reducedMotion: Bool = false

    private let defaults = UserDefaults(suiteName: SharedFontRegistrar.appGroupID) ?? .standard
    private let key = "lyrics-island.theme-store"

    init() {
        if let data = (UserDefaults(suiteName: SharedFontRegistrar.appGroupID) ?? .standard).data(forKey: key),
           let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            selectedThemeID = saved.selectedThemeID
            appearanceMode = saved.appearanceMode
            backgroundMode = saved.backgroundMode
            customPrimaryHex = saved.customPrimaryHex
            lyricAnimationStyle = saved.lyricAnimationStyle
            animationStrength = saved.animationStrength
            lyricFontName = saved.lyricFontName
            interfaceFontName = saved.interfaceFontName
            fontRecords = saved.fontRecords
        } else {
            selectedThemeID = "red"
            appearanceMode = .dark
            backgroundMode = .coverBlur
            customPrimaryHex = nil
            lyricAnimationStyle = .shimmer
            animationStrength = 1
            lyricFontName = nil
            interfaceFontName = nil
            fontRecords = []
        }
    }

    var preset: ThemePreset {
        ThemePreset.all.first(where: { $0.id == selectedThemeID }) ?? ThemePreset.all[0]
    }

    var primary: Color {
        if let customPrimaryHex { return Color(hex: customPrimaryHex) }
        return preset.primary
    }

    var secondary: Color { preset.secondary }
    var background: Color {
        appearanceMode == .light ? preset.lightBackground : preset.darkBackground
    }

    var interfaceFont: Font { interfaceFontName.map { .custom($0, size: 16) } ?? .system(size: 16) }
    var lyricFont: Font { lyricFontName.map { .custom($0, size: 20) } ?? .system(size: 20, weight: .semibold) }

    func setTheme(_ theme: ThemePreset) {
        selectedThemeID = theme.id
        customPrimaryHex = nil
    }

    func removeFont(_ font: CustomFontRecord) {
        if lyricFontName == font.familyName { lyricFontName = nil }
        if interfaceFontName == font.familyName { interfaceFontName = nil }
        fontRecords.removeAll { $0.id == font.id }
        CTFontManagerUnregisterFontsForURL(URL(fileURLWithPath: font.filePath) as CFURL, .process, nil)
        try? FileManager.default.removeItem(atPath: font.filePath)
    }

    private func save() {
        let snapshot = Snapshot(selectedThemeID: selectedThemeID,
                                appearanceMode: appearanceMode,
                                backgroundMode: backgroundMode,
                                customPrimaryHex: customPrimaryHex,
                                lyricAnimationStyle: lyricAnimationStyle,
                                animationStrength: animationStrength,
                                lyricFontName: lyricFontName,
                                interfaceFontName: interfaceFontName,
                                fontRecords: fontRecords)
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: key)
        }
    }

    private struct Snapshot: Codable {
        let selectedThemeID: String
        let appearanceMode: AppearanceMode
        let backgroundMode: BackgroundMode
        let customPrimaryHex: String?
        let lyricAnimationStyle: LyricAnimationStyle
        let animationStrength: Double
        let lyricFontName: String?
        let interfaceFontName: String?
        let fontRecords: [CustomFontRecord]
    }
}
