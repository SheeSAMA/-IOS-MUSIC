import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct QRLoginView: View {
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @State private var isGenerating = false

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Button("关闭") { account.cancelLogin(); dismiss() }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Text("网易云音乐登录").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button("重新生成") { Task { await generate() } }
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary)
            }
            .padding(.top, 8)
            Spacer(minLength: 6)
            if let session = account.loginSession {
                QRCodeImage(value: session.qrURL.absoluteString)
                    .frame(width: 220, height: 220)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.16), radius: 20, y: 9)
                Text("用网易云音乐 App 扫描二维码").font(.system(size: 15, weight: .semibold))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.05)).frame(width: 244, height: 244)
                    if isGenerating { ProgressView().tint(theme.primary) }
                    else { Image(systemName: "qrcode").font(.system(size: 54, weight: .ultraLight)).foregroundStyle(.white.opacity(0.45)) }
                }
                Text("正在准备安全登录二维码").font(.system(size: 14, weight: .medium))
            }
            Text(account.loginMessage)
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(minHeight: 28)
            HStack(spacing: 7) {
                Image(systemName: "lock.fill").foregroundStyle(theme.primary)
                Text("登录 Cookie 仅保存在本机 Keychain")
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 10, weight: .medium))
            Spacer(minLength: 6)
        }
        .padding(.horizontal, 24).padding(.bottom, 20)
        .background(theme.background.ignoresSafeArea())
        .task { await generate() }
        .onChange(of: account.showingLogin) { isShowing in
            if !isShowing { dismiss() }
        }
        .onDisappear { account.cancelLogin() }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func generate() async {
        guard !isGenerating else { return }
        isGenerating = true
        account.showingLogin = true
        await account.startQRLogin()
        isGenerating = false
    }
}

private struct QRCodeImage: View {
    let value: String
    private let context = CIContext()

    var body: some View {
        if let image = makeImage() {
            Image(uiImage: image).interpolation(.none).resizable().scaledToFit().padding(10)
                .accessibilityLabel("网易云音乐登录二维码")
        } else {
            Image(systemName: "qrcode")
                .resizable().scaledToFit().foregroundStyle(.black.opacity(0.7)).padding(20)
        }
    }

    private func makeImage() -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cgImage = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
