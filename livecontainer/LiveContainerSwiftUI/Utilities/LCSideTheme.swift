//
//  LCSideTheme.swift
//  LiveContainerSwiftUI
//
//  Side Loader 定制主题：主题色、自定义背景与毛玻璃外观
//

import SwiftUI
import UIKit
import Combine
import PhotosUI

final class LCSideTheme: ObservableObject {
    static let shared = LCSideTheme()

    struct Preset: Identifiable {
        let id: String
        let name: String
        let hex: String
    }

    let presets: [Preset] = [
        Preset(id: "aurora", name: "极光靛紫", hex: "#7C5CFF"),
        Preset(id: "cyan", name: "赛博青蓝", hex: "#22D3EE"),
        Preset(id: "coral", name: "落日珊瑚", hex: "#FF6B6B"),
        Preset(id: "mint", name: "翡翠薄荷", hex: "#10B981"),
        Preset(id: "sapphire", name: "蓝宝石", hex: "#3B82F6"),
        Preset(id: "gold", name: "赛博金黄", hex: "#F59E0B"),
        Preset(id: "pink", name: "电光粉", hex: "#EC4899")
    ]

    private static let accentKey = "LCSideAccentHex"
    private static let blurKey = "LCSideBackgroundBlur"
    private static let dimKey = "LCSideBackgroundDim"
    private static let enabledKey = "LCSideCustomBackgroundEnabled"
    static let defaultHex = "#7C5CFF"

    @Published var accentHex: String {
        didSet {
            UserDefaults.standard.set(accentHex, forKey: Self.accentKey)
            applyUIKitAppearance()
        }
    }

    @Published var backgroundImage: UIImage? {
        didSet { applyUIKitAppearance() }
    }

    @Published var backgroundBlur: Double {
        didSet { UserDefaults.standard.set(backgroundBlur, forKey: Self.blurKey) }
    }

    @Published var backgroundDim: Double {
        didSet { UserDefaults.standard.set(backgroundDim, forKey: Self.dimKey) }
    }

    @Published var useCustomBackground: Bool {
        didSet { UserDefaults.standard.set(useCustomBackground, forKey: Self.enabledKey) }
    }

    var accentUIColor: UIColor {
        UIColor(lcHex: accentHex) ?? UIColor(red: 0.486, green: 0.361, blue: 1.0, alpha: 1.0)
    }

    var accentColor: Color {
        Color(uiColor: accentUIColor)
    }

    private static var backgroundFileURL: URL {
        LCPath.docPath.appendingPathComponent("LCSideBackground.jpg")
    }

    private init() {
        let defaults = UserDefaults.standard
        self.accentHex = defaults.string(forKey: Self.accentKey) ?? Self.defaultHex
        self.backgroundBlur = defaults.object(forKey: Self.blurKey) == nil ? 6.0 : defaults.double(forKey: Self.blurKey)
        self.backgroundDim = defaults.object(forKey: Self.dimKey) == nil ? 0.35 : defaults.double(forKey: Self.dimKey)
        self.useCustomBackground = defaults.object(forKey: Self.enabledKey) == nil ? true : defaults.bool(forKey: Self.enabledKey)
        if let data = try? Data(contentsOf: Self.backgroundFileURL) {
            self.backgroundImage = UIImage(data: data)
        } else {
            self.backgroundImage = nil
        }
    }

    // MARK: - 背景图片

    func setBackgroundImage(_ image: UIImage) {
        let resized = image.lcResized(maxDimension: 2000)
        if let data = resized.jpegData(compressionQuality: 0.88) {
            try? data.write(to: Self.backgroundFileURL, options: .atomic)
        }
        self.backgroundImage = resized
        if !self.useCustomBackground {
            self.useCustomBackground = true
        }
    }

    func removeBackgroundImage() {
        try? FileManager.default.removeItem(at: Self.backgroundFileURL)
        self.backgroundImage = nil
    }

    func resetAll() {
        removeBackgroundImage()
        self.accentHex = Self.defaultHex
        self.backgroundBlur = 6.0
        self.backgroundDim = 0.35
        self.useCustomBackground = true
    }

    // MARK: - 背景视图

    var backgroundView: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.043, green: 0.027, blue: 0.094),
                    Color(red: 0.094, green: 0.063, blue: 0.212),
                    Color(red: 0.165, green: 0.082, blue: 0.329),
                    Color(red: 0.071, green: 0.051, blue: 0.173)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color(red: 0.486, green: 0.361, blue: 1.0).opacity(0.45))
                .frame(width: 420, height: 420)
                .blur(radius: 110)
                .offset(x: 170, y: -300)
            Circle()
                .fill(Color(red: 0.878, green: 0.310, blue: 0.690).opacity(0.28))
                .frame(width: 400, height: 400)
                .blur(radius: 120)
                .offset(x: -170, y: 260)
            Circle()
                .fill(Color(red: 0.133, green: 0.827, blue: 0.933).opacity(0.16))
                .frame(width: 360, height: 360)
                .blur(radius: 120)
                .offset(x: 60, y: 520)

            if useCustomBackground, let image = backgroundImage {
                GeometryReader { geo in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(1.08)
                        .blur(radius: CGFloat(self.backgroundBlur))
                        .overlay(Color.black.opacity(self.backgroundDim))
                        .clipped()
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - UIKit 全局外观

    func applyUIKitAppearance() {
        let accent = accentUIColor

        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.backgroundColor = UIColor(red: 0.06, green: 0.04, blue: 0.12, alpha: 0.32)
        nav.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        nav.shadowColor = .clear
        nav.titleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold)
        ]
        nav.largeTitleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 34, weight: .heavy)
        ]
        let navBar = UINavigationBar.appearance()
        navBar.standardAppearance = nav
        navBar.scrollEdgeAppearance = nav
        navBar.compactAppearance = nav
        navBar.tintColor = accent

        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        tab.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        tab.backgroundColor = UIColor(red: 0.07, green: 0.05, blue: 0.13, alpha: 0.72)
        tab.shadowColor = UIColor.white.withAlphaComponent(0.08)
        for item in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            item.normal.iconColor = UIColor.white.withAlphaComponent(0.55)
            item.normal.titleTextAttributes = [
                .foregroundColor: UIColor.white.withAlphaComponent(0.55),
                .font: UIFont.systemFont(ofSize: 10, weight: .medium)
            ]
            item.selected.iconColor = accent
            item.selected.titleTextAttributes = [
                .foregroundColor: accent,
                .font: UIFont.systemFont(ofSize: 10, weight: .bold)
            ]
        }
        let tabBar = UITabBar.appearance()
        tabBar.standardAppearance = tab
        if #available(iOS 15.0, *) {
            tabBar.scrollEdgeAppearance = tab
        }
        tabBar.tintColor = accent
        tabBar.unselectedItemTintColor = UIColor.white.withAlphaComponent(0.55)

        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.tintColor = accent
            }
        }
    }
}

// MARK: - 隐藏系统滚动背景（兼容 iOS 15）

extension View {
    @ViewBuilder
    func lcHideScrollBackground() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
        } else {
            self
        }
    }
}

// MARK: - 颜色与图片工具

extension UIColor {
    convenience init?(lcHex: String) {
        var value = lcHex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let rgb = UInt64(value, radix: 16) else { return nil }
        self.init(
            red: CGFloat((rgb & 0xFF0000) >> 16) / 255.0,
            green: CGFloat((rgb & 0x00FF00) >> 8) / 255.0,
            blue: CGFloat(rgb & 0x0000FF) / 255.0,
            alpha: 1.0
        )
    }

    var lcHexString: String {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            return String(format: "#%02lX%02lX%02lX", lroundf(Float(r * 255)), lroundf(Float(g * 255)), lroundf(Float(b * 255)))
        }
        return LCSideTheme.defaultHex
    }
}

extension UIImage {
    func lcResized(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        guard maxSide > maxDimension else { return self }
        let ratio = maxDimension / maxSide
        let newSize = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            self.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

// MARK: - 背景图片选择器

struct LCPhotoPicker: UIViewControllerRepresentable {
    var onPicked: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: LCPhotoPicker

        init(_ parent: LCPhotoPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else {
                self.parent.onPicked(nil)
                return
            }
            provider.loadObject(ofClass: UIImage.self) { image, _ in
                DispatchQueue.main.async {
                    self.parent.onPicked(image as? UIImage)
                }
            }
        }
    }
}

// MARK: - 外观定制页面

struct LCAppearanceSettingsView: View {
    @ObservedObject private var theme = LCSideTheme.shared
    @State private var showingPhotoPicker = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Label("lc.appearance.accent".loc, systemImage: "paintpalette.fill")
                    Spacer()
                    ColorPicker("", selection: Binding(
                        get: { theme.accentColor },
                        set: { theme.accentHex = UIColor($0).lcHexString }
                    ))
                    .labelsHidden()
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(theme.presets) { preset in
                            Button {
                                theme.accentHex = preset.hex
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle()
                                            .fill(Color(uiColor: UIColor(lcHex: preset.hex) ?? .systemBlue))
                                            .frame(width: 34, height: 34)
                                        if theme.accentHex.uppercased() == preset.hex.uppercased() {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundColor(.white)
                                        }
                                    }
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white.opacity(theme.accentHex.uppercased() == preset.hex.uppercased() ? 0.9 : 0.2), lineWidth: 1.5)
                                    )
                                    Text(preset.name)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.white.opacity(0.8))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Label("lc.appearance.theme".loc, systemImage: "paintbrush.pointed.fill")
            } footer: {
                Text("lc.appearance.themeDesc".loc)
            }

            Section {
                Toggle(isOn: $theme.useCustomBackground) {
                    Label("lc.appearance.enableBg".loc, systemImage: "photo.on.rectangle.angled")
                }
                .tint(theme.accentColor)

                Button {
                    showingPhotoPicker = true
                } label: {
                    Label(theme.backgroundImage == nil ? "lc.appearance.choose".loc : "lc.appearance.change".loc, systemImage: "photo.fill")
                }

                if theme.backgroundImage != nil {
                    Button(role: .destructive) {
                        theme.removeBackgroundImage()
                    } label: {
                        Label("lc.appearance.remove".loc, systemImage: "trash.fill")
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("lc.appearance.blur".loc, systemImage: "drop.fill")
                        Spacer()
                        Text("\(Int(theme.backgroundBlur))")
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $theme.backgroundBlur, in: 0...20, step: 1)
                        .tint(theme.accentColor)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("lc.appearance.dim".loc, systemImage: "circle.lefthalf.filled")
                        Spacer()
                        Text(String(format: "%.2f", theme.backgroundDim))
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $theme.backgroundDim, in: 0...0.75, step: 0.05)
                        .tint(theme.accentColor)
                }
            } header: {
                Label("lc.appearance.background".loc, systemImage: "photo.stack.fill")
            } footer: {
                Text("lc.appearance.footer".loc)
            }

            Section {
                Button(role: .destructive) {
                    theme.resetAll()
                } label: {
                    Label("lc.appearance.reset".loc, systemImage: "arrow.counterclockwise")
                }
            }
        }
        .lcHideScrollBackground()
        .background(theme.backgroundView)
        .navigationTitle("lc.appearance.title".loc)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingPhotoPicker) {
            LCPhotoPicker { image in
                showingPhotoPicker = false
                if let image = image {
                    theme.setBackgroundImage(image)
                }
            }
        }
    }
}
