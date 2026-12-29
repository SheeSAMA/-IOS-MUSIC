import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var fonts: FontStore
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var player: PlayerStore
    @AppStorage("lyrics-island.backgroundPreset") private var backgroundPreset = 0
    @AppStorage("lyrics-island.backgroundBlur") private var backgroundBlur = 60.0
    @AppStorage("lyrics-island.backgroundDim") private var backgroundDim = 0.5
    @AppStorage("lyrics-island.customBackgroundPath") private var customBackgroundPath = ""
    @State private var showingFontImporter = false
    @State private var showingImageImporter = false
    @State private var showingLogin = false
    @State private var showCopied = false

    private let gradients: [(String, [Color])] = [
        ("深空", [Color(hex: "111827"), Color(hex: "392A50")]),
        ("晚霞", [Color(hex: "F48C75"), Color(hex: "734A7C")]),
        ("薄荷", [Color(hex: "173B3A"), Color(hex: "6AC7A7")]),
        ("樱粉", [Color(hex: "5C304B"), Color(hex: "F3A6C3")]),
        ("石墨", [Color(hex: "101114"), Color(hex: "535967")]),
        ("海洋", [Color(hex: "102D48"), Color(hex: "45A3BA")]),
        ("落日", [Color(hex: "753D3F"), Color(hex: "F7AE5C")]),
        ("极光", [Color(hex: "162F43"), Color(hex: "8E6BC1")])
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 19) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("设置").font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("让歌词岛更像你的音乐空间").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                accountSection
                appearanceSection
                lyricMotionSection
                islandSection
                playbackSection
                aboutSection
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 32)
        }
        .background(theme.background)
        .fileImporter(isPresented: $showingFontImporter, allowedContentTypes: [.font], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): urls.forEach { fonts.importFont(from: $0) }
            case .failure(let error): fonts.lastError = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $showingImageImporter, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedFontRegistrar.appGroupID) else { return }
            let destination = container.appendingPathComponent("background-\(UUID().uuidString).\(url.pathExtension)")
            do {
                try FileManager.default.copyItem(at: url, to: destination)
                customBackgroundPath = destination.path
                theme.backgroundMode = .customImage
            } catch {
                fonts.lastError = "图片导入失败：\(error.localizedDescription)"
            }
        }
        .sheet(isPresented: $showingLogin) { QRLoginView() }
        .alert("字体导入未完成", isPresented: Binding(get: { fonts.lastError != nil }, set: { if !$0 { fonts.lastError = nil } })) {
            Button("好", role: .cancel) { fonts.lastError = nil }
        } message: { Text(fonts.lastError ?? "") }
    }

    private var accountSection: some View {
        SettingCard(title: "网易云音乐", icon: "music.note.list") {
            HStack(spacing: 11) {
                ZStack {
                    Circle().fill(account.isLoggedIn ? theme.primary : .gray.opacity(0.4))
                    if let avatarURL = account.user?.avatarURL {
                        AsyncImage(url: avatarURL) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                        }
                        .clipShape(Circle())
                    } else {
                        Image(systemName: "person.fill").font(.system(size: 15)).foregroundStyle(.white)
                    }
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.isLoggedIn ? account.displayName : "尚未登录").font(.system(size: 14, weight: .semibold))
                    Text(account.isLoggedIn ? "歌单与红心已连接" : "扫码后同步歌单、收藏和每日推荐")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(account.isLoggedIn ? "退出" : "扫码登录") {
                    if account.isLoggedIn { account.logout() } else { showingLogin = true }
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary)
                .buttonStyle(.plain)
            }
            if let error = account.lastError {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var appearanceSection: some View {
        SettingCard(title: "外观", icon: "circle.lefthalf.filled") {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 8) {
                    ForEach(ThemePreset.all) { preset in
                        Button { theme.setTheme(preset) } label: {
                            Circle().fill(preset.primary).frame(width: 28, height: 28)
                                .overlay(Circle().stroke(.white.opacity(theme.selectedThemeID == preset.id ? 0.9 : 0), lineWidth: 2).padding(-3))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain).accessibilityLabel(preset.name)
                    }
                }
                Text(ThemePreset.all.first(where: { $0.id == theme.selectedThemeID })?.name ?? "自定义主题")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                ColorPicker("自定义主色", selection: Binding(get: { theme.primary }, set: { theme.customPrimaryHex = $0.lyricsIslandHex }))
                    .font(.system(size: 13))
                Picker("外观模式", selection: $theme.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .pickerStyle(.segmented)

                Divider().overlay(.white.opacity(0.06))
                VStack(alignment: .leading, spacing: 10) {
                    Text("播放页背景").font(.system(size: 13, weight: .medium))
                    ForEach(BackgroundMode.allCases) { mode in
                        Button {
                            if mode == .customImage && customBackgroundPath.isEmpty {
                                showingImageImporter = true
                            } else { theme.backgroundMode = mode }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: theme.backgroundMode == mode ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(theme.backgroundMode == mode ? theme.primary : .secondary)
                                Text(mode.title).font(.system(size: 12)).foregroundStyle(.primary)
                                Spacer()
                                if mode == .customImage && !customBackgroundPath.isEmpty {
                                    Text("已导入").font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                if theme.backgroundMode == .presetGradient {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
                        ForEach(gradients.indices, id: \.self) { index in
                            Button { backgroundPreset = index } label: {
                                LinearGradient(colors: gradients[index].1, startPoint: .topLeading, endPoint: .bottomTrailing)
                                    .overlay(alignment: .bottomLeading) {
                                        Text(gradients[index].0).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).padding(7)
                                    }
                                    .frame(height: 53)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(backgroundPreset == index ? theme.primary : .clear, lineWidth: 2))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                if theme.backgroundMode == .customImage {
                    HStack { Text("模糊"); Slider(value: $backgroundBlur, in: 0...80); Text("\(Int(backgroundBlur))") }.font(.system(size: 10))
                    HStack { Text("暗化"); Slider(value: $backgroundDim, in: 0...0.7); Text("\(Int(backgroundDim * 100))%") }.font(.system(size: 10))
                    Button("更换背景图片") { showingImageImporter = true }.font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary)
                }

                Divider().overlay(.white.opacity(0.06))
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Text("自定义字体").font(.system(size: 13, weight: .medium))
                        Spacer()
                        Button { showingFontImporter = true } label: { Label("导入字体", systemImage: "plus") }
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.primary)
                    }
                    Text("歌词和界面字体可以分别设置。字体也会同步到灵动岛。")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    fontPicker(title: "歌词字体", selection: $theme.lyricFontName)
                    fontPicker(title: "界面字体", selection: $theme.interfaceFontName)
                    if theme.fontRecords.isEmpty {
                        Text("导入 TTF 或 OTF 文件后可在这里预览和选择")
                            .font(.system(size: 11)).foregroundStyle(.tertiary)
                    } else {
                        ForEach(theme.fontRecords) { font in
                            HStack(spacing: 8) {
                                Text("夜空中最亮的星 Aa 123").font(.custom(font.familyName, size: 13)).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(font.familyName).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                                Button(role: .destructive) { theme.removeFont(font) } label: {
                                    Image(systemName: "trash").font(.system(size: 11)).foregroundStyle(.secondary)
                                }.buttonStyle(.plain)
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }
            }
        }
    }

    private var lyricMotionSection: some View {
        SettingCard(title: "歌词动效", icon: "text.word.spacing") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(LyricAnimationStyle.allCases) { style in
                    Button { theme.lyricAnimationStyle = style } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: theme.lyricAnimationStyle == style ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(theme.lyricAnimationStyle == style ? theme.primary : .secondary).padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(style.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                                Text(style.description).font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }.buttonStyle(.plain)
                }
                Divider().overlay(.white.opacity(0.06))
                HStack {
                    Text("动效强度").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(theme.animationStrength < 0.75 ? "弱" : (theme.animationStrength > 1.25 ? "强" : "标准"))
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.primary)
                }
                Slider(value: $theme.animationStrength, in: 0.5...1.5, step: 0.5)
                Text("低电量或开启系统减弱动态效果时，歌词动效会自动简化。灵动岛始终使用逐字高亮。")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    private var islandSection: some View {
        SettingCard(title: "灵动岛与锁屏", icon: "rectangle.topthird.inset.filled") {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("播放时显示歌词", isOn: $player.liveActivityEnabled).font(.system(size: 13))
                Toggle("灵动岛歌词优先", isOn: $player.islandLyricsPriority).font(.system(size: 13))
                Text("开启后播放时灵动岛显示封面和歌词，而不是系统播放岛；代价是锁屏的系统媒体卡片不显示，控制可用灵动岛和耳机按键。")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("逐字高亮", isOn: $player.liveWordHighlightEnabled).font(.system(size: 13))
                Toggle("预览下一句", isOn: $player.liveNextLineEnabled).font(.system(size: 13))

                Divider().overlay(.white.opacity(0.06))
                Text("歌词动效").font(.system(size: 13, weight: .medium))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(IslandLyricStyle.allCases) { style in
                        Button { player.islandStyle = style } label: {
                            VStack(spacing: 3) {
                                Text("歌词岛")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(player.islandStyle == style ? .white : theme.primary)
                                Text(style.title)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(player.islandStyle == style ? .white.opacity(0.85) : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(player.islandStyle == style ? theme.primary : .white.opacity(0.055),
                                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(player.islandStyle.subtitle).font(.system(size: 10)).foregroundStyle(.secondary)

                Divider().overlay(.white.opacity(0.06))
                Text("岛上配色").font(.system(size: 13, weight: .medium))
                HStack(spacing: 8) {
                    ForEach(IslandColorTheme.allCases) { colorTheme in
                        Button { player.islandColor = colorTheme } label: {
                            Circle()
                                .fill(colorTheme.hexPair.map { Color(hex: $0.0) } ?? theme.primary)
                                .frame(width: 27, height: 27)
                                .overlay(Circle().stroke(.white.opacity(player.islandColor == colorTheme ? 0.95 : 0.12),
                                                         lineWidth: player.islandColor == colorTheme ? 2 : 1)
                                    .padding(-3))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(colorTheme.title)
                    }
                }
                Text(player.islandColor.title).font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    private var playbackSection: some View {
        SettingCard(title: "音质与音效", icon: "headphones") {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("当前歌曲音质").font(.system(size: 13, weight: .medium))
                    Spacer()
                    if let info = player.currentQualityInfo {
                        Text(info.displayText)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.primary)
                            .lineLimit(1)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                    ForEach(AudioQuality.allCases) { quality in
                        qualityCard(quality)
                    }
                }
                Text("实际音质以歌曲版权和账号权益为准，拿不到所选档位时会自动降级。切换后当前歌曲会以新音质重新加载并保持进度。")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().overlay(.white.opacity(0.06))
                HStack {
                    Text("音效滤镜").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text(player.soundEffect.title)
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.primary)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(SoundEffectPreset.allCases) { preset in
                        Button { player.soundEffect = preset } label: {
                            VStack(spacing: 5) {
                                Image(systemName: preset.icon)
                                    .font(.system(size: 15, weight: .semibold))
                                Text(preset.title)
                                    .font(.system(size: 11, weight: .medium)).lineLimit(1)
                            }
                            .foregroundStyle(player.soundEffect == preset ? .white : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(player.soundEffect == preset ? theme.primary : .white.opacity(0.055),
                                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(player.soundEffect.subtitle).font(.system(size: 10)).foregroundStyle(.secondary)

                Divider().overlay(.white.opacity(0.06))
                Toggle("仅 Wi‑Fi 加载高音质", isOn: $player.wifiOnlyHighQuality).font(.system(size: 13))
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已缓存歌曲").font(.system(size: 13))
                        Text("\(player.cachedSongCount) 首 · \(player.cacheSizeText)").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("清除缓存") { player.clearCache() }
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.primary)
                }
            }
        }
    }

    private func qualityCard(_ quality: AudioQuality) -> some View {
        let selected = player.audioQuality == quality
        return Button { player.setAudioQuality(quality) } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: quality.icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(selected ? .white : theme.primary)
                    Spacer(minLength: 0)
                    if let badge = quality.badge {
                        Text(badge)
                            .font(.system(size: 8, weight: .black, design: .rounded))
                            .foregroundStyle(Color(hex: "3A2A12"))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(LinearGradient(colors: [Color(hex: "F6D48A"), Color(hex: "D9A94A")],
                                                       startPoint: .leading, endPoint: .trailing),
                                        in: Capsule())
                    }
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(.white)
                    }
                }
                Text(quality.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(selected ? .white : .primary)
                    .lineLimit(1)
                Text(quality.subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(selected ? .white.opacity(0.8) : .secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(selected ? theme.primary : .white.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13)
                .stroke(selected ? .clear : .white.opacity(0.06), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var aboutSection: some View {
        SettingCard(title: "关于与隐私", icon: "lock.shield") {
            VStack(alignment: .leading, spacing: 8) {
                Text("网易云接口为非官方接口，可能随时变化或触发账号风控。仅供个人自用，Cookie 保存在设备 Keychain，不会上传到第三方服务。")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("无版权或 VIP 权益不足的歌曲会按账号权限处理，不会绕过限制。")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func fontPicker(title: String, selection: Binding<String?>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                fontChoice("系统默认", selected: selection.wrappedValue == nil) { selection.wrappedValue = nil }
                ForEach(theme.fontRecords) { font in
                    fontChoice(font.familyName, selected: selection.wrappedValue == font.familyName) { selection.wrappedValue = font.familyName }
                }
            }
        }
    }

    private func fontChoice(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.system(size: 10, weight: .medium)).lineLimit(1)
                .foregroundStyle(selected ? .white : .primary)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(selected ? theme.primary : .white.opacity(0.06), in: Capsule())
        }.buttonStyle(.plain)
    }
}

struct SettingCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon).font(.system(size: 14, weight: .semibold))
            content
        }
        .padding(15)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.055), lineWidth: 1))
    }
}

private extension Color {
    var lyricsIslandHex: String {
        let ui = UIColor(self)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 1
        ui.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return String(format: "%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
    }
}
