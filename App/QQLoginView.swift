import SwiftUI
import WebKit

/// QQ音乐扫码登录：内嵌 QQ互联登录页（桌面 UA），用户用手机QQ扫码确认后，
/// 轮询 WebView 的 Cookie，拿到 uin + qqmusic_key 即保存到钥匙串。
/// 与网易云扫码登录互不影响，两个账号可同时登录。
struct QQLoginView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var status = "用手机QQ扫描二维码登录QQ音乐"
    let onLoggedIn: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Text(status).font(.system(size: 13)).foregroundStyle(.secondary)
                    .padding(.top, 8)
                QQLoginWebView { cookie in
                    do {
                        try QQMusicAPI.shared.saveCookie(cookie)
                        status = "登录成功，正在同步歌单…"
                        onLoggedIn()
                        dismiss()
                    } catch {
                        status = "保存失败：\(error.localizedDescription)"
                    }
                } onStatus: { status = $0 }
            }
            .navigationTitle("登录QQ音乐")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
    }
}

private struct QQLoginWebView: UIViewRepresentable {
    let onCookie: (String) -> Void
    let onStatus: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCookie: onCookie, onStatus: onStatus) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        let loginURL = "https://xui.ptlogin2.qq.com/cgi-bin/xlogin?appid=716027609&daid=383&style=33&theme=2&login_text=%E6%8E%88%E6%9D%83%E5%B9%B6%E7%99%BB%E5%BD%95&hide_title_bar=1&hide_border=1&target=self&s_url=https%3A%2F%2Fy.qq.com%2Fportal%2Fprofile.html&pt_3rd_aid=100497308"
        if let url = URL(string: loginURL) {
            webView.load(URLRequest(url: url))
        }
        context.coordinator.startPolling()
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCookie: (String) -> Void
        let onStatus: (String) -> Void
        weak var webView: WKWebView?
        private var timer: Timer?
        private var exchanged = false
        private var finished = false

        init(onCookie: @escaping (String) -> Void, onStatus: @escaping (String) -> Void) {
            self.onCookie = onCookie
            self.onStatus = onStatus
        }

        func startPolling() {
            timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                self?.checkCookies()
            }
        }

        private func checkCookies() {
            guard !finished, let webView else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self, !self.finished else { return }
                let dict = Dictionary(cookies.map { ($0.name, $0.value) }, uniquingKeysWith: { _, new in new })
                let hasUin = dict["uin"].map { !$0.isEmpty && $0 != "o0" } ?? false
                let hasMusicKey = dict["qqmusic_key"] != nil || dict["qm_keyst"] != nil
                if hasUin && hasMusicKey {
                    self.finished = true
                    self.timer?.invalidate()
                    let header = dict.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
                    DispatchQueue.main.async { self.onCookie(header) }
                } else if hasUin && dict["p_skey"] != nil && !self.exchanged {
                    // QQ互联已登录但音乐票据还没换：回 y.qq.com 让它完成换票
                    self.exchanged = true
                    DispatchQueue.main.async {
                        self.onStatus("已扫码，正在换取QQ音乐登录票据…")
                        if let url = URL(string: "https://y.qq.com/") {
                            self.webView?.load(URLRequest(url: url))
                        }
                    }
                }
            }
        }
    }
}

/// QQ一起听邀请链接加入：QQ没有给第三方的一起听接口，邀请链接本身是
/// 官方 H5/唤起页。这里在应用内用已登录的 Cookie 打开邀请链接完成加入，
/// 也可一键跳到QQ音乐 App 打开。
struct QQTogetherJoinView: View {
    let link: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("正在用你的QQ音乐账号打开邀请链接，页面里点加入即可同步听歌。若页面要求打开QQ音乐App，用右上角按钮跳转。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(12)
                QQTogetherWebView(link: link)
            }
            .navigationTitle("加入QQ一起听")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("在QQ音乐打开") {
                        if let url = URL(string: link) { openURL(url) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } }
            }
        }
    }
}

private struct QQTogetherWebView: UIViewRepresentable {
    let link: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        // 注入已保存的QQ音乐 Cookie，让邀请页直接以登录态打开
        if let cookie = QQMusicAPI.shared.cookie {
            let store = config.websiteDataStore.httpCookieStore
            let group = DispatchGroup()
            for part in cookie.split(separator: ";") {
                let kv = part.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { continue }
                let name = kv[0].trimmingCharacters(in: .whitespaces)
                let value = kv[1].trimmingCharacters(in: .whitespaces)
                for domain in [".qq.com", "y.qq.com"] {
                    if let httpCookie = HTTPCookie(properties: [
                        .name: name, .value: value, .domain: domain, .path: "/",
                        .secure: "TRUE",
                        .expires: Date().addingTimeInterval(30 * 24 * 3600)
                    ]) {
                        group.enter()
                        store.setCookie(httpCookie) { group.leave() }
                    }
                }
            }
            group.notify(queue: .main) {
                if let url = URL(string: link) { webView.load(URLRequest(url: url)) }
            }
        } else if let url = URL(string: link) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
