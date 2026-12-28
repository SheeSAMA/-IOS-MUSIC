import Foundation

/// App Group 解析：AltStore / SideStore 用免费 Apple ID 重签时，会把
/// App Group 改名成「原名 + 你的 Team ID」，并把新名字写进主 App
/// Info.plist 的 ALTAppGroups。代码里写死原 group 名的话，
/// containerURL 会返回 nil，Live Activity 扩展读不到共享的字体和设置——
/// App 装得上、岛也出得来，但字体/主题共享是死的。
///
/// 用法：把这个文件放进 Shared/，主 App 和 Live Activity Extension
/// 都编进去；所有共享读写都走 AppGroup.containerURL / AppGroup.defaults，
/// 不要再直接写 group 字符串。
enum AppGroup {
    /// 工程里 entitlements 声明的原始 group 名，改成你们 project.yml 里的那个。
    static let fallbackID = "group.com.lyricsisland.app"

    /// 实际可用的 group 名：优先 ALTAppGroups 里能打开容器的那个，
    /// 其次原始名；都打不开就返回原始名（调用方靠 containerURL 是否为 nil 降级）。
    static var id: String {
        let candidates = altStoreGroupIDs + [fallbackID]
        for candidate in candidates {
            if FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: candidate) != nil {
                return candidate
            }
        }
        return fallbackID
    }

    /// 共享容器目录（字体文件放这里）。nil = 共享不可用，调用方降级：
    /// 岛内字体回退系统字体，设置不共享但不崩。
    static var containerURL: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: id)
    }

    /// 共享 UserDefaults（主题/背景/歌词动效设置放这里）。
    static var defaults: UserDefaults {
        UserDefaults(suiteName: id) ?? .standard
    }

    private static var altStoreGroupIDs: [String] {
        // AltServer 重签时会给主 App 和每个扩展的 Info.plist 都写入
        // ALTAppGroups，所以扩展进程里读自己的 Bundle.main 也能拿到
        // 改名后的 group。上面再用 containerURL 实测一遍，是防
        // 键存在但容器打不开的情况（比如换了别的重签工具）。
        (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String]) ?? []
    }
}
