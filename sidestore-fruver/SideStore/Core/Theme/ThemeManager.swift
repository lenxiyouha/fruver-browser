//
//  ThemeManager.swift
//  Side Loader (SideFruver)
//
//  统一管理主题色、背景图片与全局视觉风格。
//

import UIKit
import Combine
import CoreImage

public struct ThemePreset: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let hex: String

    public var color: UIColor {
        UIColor(hex: hex) ?? .defaultAltPrimary
    }

    public static let presets: [ThemePreset] = [
        ThemePreset(id: "aurora", name: "Aurora Indigo", hex: ThemeManager.defaultPrimaryHex),
        ThemePreset(id: "cyan", name: "Cyber Cyan", hex: "#22D3EE"),
        ThemePreset(id: "coral", name: "Sunset Coral", hex: "#FF6B6B"),
        ThemePreset(id: "mint", name: "Emerald Mint", hex: "#10B981"),
        ThemePreset(id: "sapphire", name: "Sapphire Blue", hex: "#3B82F6"),
        ThemePreset(id: "gold", name: "Cyberpunk Gold", hex: "#F59E0B"),
        ThemePreset(id: "pink", name: "Electric Pink", hex: "#EC4899")
    ]
}

public final class ThemeManager: ObservableObject {
    public static let shared = ThemeManager()
    public static let themeDidChangeNotification = Notification.Name("SideStoreThemeDidChangeNotification")
    public static let backgroundDidChangeNotification = Notification.Name("SideLoaderBackgroundDidChangeNotification")

    public static let defaultPrimaryHex = "#7C5CFF"

    private static let userDefaultsKey = "userCustomThemeHex"
    private static let blurKey = "sideLoaderBackgroundBlur"
    private static let dimKey = "sideLoaderBackgroundDim"
    private static let enabledKey = "sideLoaderCustomBackgroundEnabled"

    /// 主题主色
    @Published public var primaryColor: UIColor {
        didSet {
            UserDefaults.standard.set(primaryColor.hexString, forKey: Self.userDefaultsKey)
            NotificationCenter.default.post(name: Self.themeDidChangeNotification, object: primaryColor)
            SideLoaderUI.applyAccentColor(primaryColor)
        }
    }

    /// 自定义背景原图（保存在 Documents 中）
    @Published public var backgroundImage: UIImage? {
        didSet {
            backgroundRevision += 1
            scheduleBackgroundRefresh()
        }
    }

    /// 背景模糊半径（0 ~ 20）
    @Published public var backgroundBlur: Double {
        didSet {
            UserDefaults.standard.set(backgroundBlur, forKey: Self.blurKey)
            scheduleBackgroundRefresh()
        }
    }

    /// 背景压暗程度（0 ~ 0.75）
    @Published public var backgroundDim: Double {
        didSet {
            UserDefaults.standard.set(backgroundDim, forKey: Self.dimKey)
            scheduleBackgroundRefresh()
        }
    }

    /// 是否启用自定义背景（默认开启：极光渐变 + 可选图片）
    @Published public var useCustomBackground: Bool {
        didSet {
            UserDefaults.standard.set(useCustomBackground, forKey: Self.enabledKey)
            scheduleBackgroundRefresh()
        }
    }

    private var cachedPattern: UIImage?
    private var cachedPatternKey: String = ""
    private var backgroundRevision: Int = 0
    private var pendingBackgroundRefresh: DispatchWorkItem?
    private var patternColorCache: UIColor?

    private init() {
        if let hex = UserDefaults.standard.string(forKey: Self.userDefaultsKey),
           let color = UIColor(hex: hex) {
            self.primaryColor = color
        } else {
            self.primaryColor = UIColor(hex: Self.defaultPrimaryHex) ?? .defaultAltPrimary
        }

        let defaults = UserDefaults.standard
        self.backgroundBlur = defaults.object(forKey: Self.blurKey) == nil ? 6.0 : defaults.double(forKey: Self.blurKey)
        self.backgroundDim = defaults.object(forKey: Self.dimKey) == nil ? 0.35 : defaults.double(forKey: Self.dimKey)
        self.useCustomBackground = defaults.object(forKey: Self.enabledKey) == nil ? true : defaults.bool(forKey: Self.enabledKey)
        self.backgroundImage = ThemeManager.loadBackgroundImage()
    }

    // MARK: - Accent

    public func resetToDefault() {
        self.primaryColor = UIColor(hex: Self.defaultPrimaryHex) ?? .defaultAltPrimary
        UserDefaults.standard.removeObject(forKey: Self.userDefaultsKey)
    }

    // MARK: - Background

    private static var backgroundFileURL: URL? {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        return documents.appendingPathComponent("sideloader-background.jpg")
    }

    private static func loadBackgroundImage() -> UIImage? {
        guard let url = backgroundFileURL, let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    /// 设置自定义背景图片（会自动压缩后保存）
    public func setBackgroundImage(_ image: UIImage) {
        let resized = image.sideLoaderResized(maxDimension: 2000)
        if let data = resized.jpegData(compressionQuality: 0.88), let url = Self.backgroundFileURL {
            try? data.write(to: url, options: .atomic)
        }
        self.backgroundImage = resized
        if !self.useCustomBackground {
            self.useCustomBackground = true
        } else {
            scheduleBackgroundRefresh()
        }
    }

    public func removeBackgroundImage() {
        if let url = Self.backgroundFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        self.backgroundImage = nil
    }

    public func resetBackground() {
        removeBackgroundImage()
        self.backgroundBlur = 6.0
        self.backgroundDim = 0.35
        self.useCustomBackground = true
    }

    private func scheduleBackgroundRefresh() {
        pendingBackgroundRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.cachedPattern = nil
            self.patternColorCache = nil
            NotificationCenter.default.post(name: Self.backgroundDidChangeNotification, object: nil)
            SideLoaderUI.refreshBackgrounds()
        }
        pendingBackgroundRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// 返回可供任意 UIKit / SwiftUI 视图使用的背景色（图案色）
    public func backgroundColor(fallback: UIColor) -> UIColor {
        guard useCustomBackground else { return fallback }
        if let cached = patternColorCache { return cached }
        guard let image = backgroundPatternImage() else { return fallback }
        let color = UIColor(patternImage: image)
        patternColorCache = color
        return color
    }

    public func backgroundPatternImage() -> UIImage? {
        let bounds = UIScreen.main.bounds
        let screenSize = bounds.size.width > 0 && bounds.size.height > 0 ? bounds.size : CGSize(width: 393, height: 852)
        let key = "\(backgroundRevision)-\(String(format: "%.0f", backgroundBlur))-\(String(format: "%.2f", backgroundDim))-\(useCustomBackground)-\(Int(screenSize.width))x\(Int(screenSize.height))"
        if let cached = cachedPattern, cachedPatternKey == key { return cached }
        guard useCustomBackground else { return nil }

        let renderSize = CGSize(width: screenSize.width * 1.5, height: screenSize.height * 1.5)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: renderSize, format: format)
        let image = renderer.image { context in
            let cg = context.cgContext
            let colors = [
                UIColor(hex: "#0B0718")!.cgColor,
                UIColor(hex: "#181036")!.cgColor,
                UIColor(hex: "#2A1554")!.cgColor,
                UIColor(hex: "#120D2C")!.cgColor
            ] as CFArray
            let locations: [CGFloat] = [0.0, 0.32, 0.68, 1.0]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) {
                cg.drawLinearGradient(gradient,
                                      start: CGPoint(x: 0, y: 0),
                                      end: CGPoint(x: renderSize.width, y: renderSize.height),
                                      options: [])
            }

            ThemeManager.drawGlow(in: cg,
                                  center: CGPoint(x: renderSize.width * 0.88, y: renderSize.height * 0.10),
                                  radius: renderSize.width * 0.85,
                                  color: UIColor(hex: "#7C5CFF")!.withAlphaComponent(0.55))
            ThemeManager.drawGlow(in: cg,
                                  center: CGPoint(x: renderSize.width * 0.06, y: renderSize.height * 0.66),
                                  radius: renderSize.width * 0.9,
                                  color: UIColor(hex: "#E04FB0")!.withAlphaComponent(0.28))
            ThemeManager.drawGlow(in: cg,
                                  center: CGPoint(x: renderSize.width * 0.55, y: renderSize.height * 1.02),
                                  radius: renderSize.width * 0.75,
                                  color: UIColor(hex: "#22D3EE")!.withAlphaComponent(0.16))

            if let photo = backgroundImage {
                let source = backgroundBlur > 0.5 ? (ThemeManager.blurred(photo, radius: backgroundBlur) ?? photo) : photo
                let drawRect = ThemeManager.aspectFillRect(for: source.size, in: CGRect(origin: .zero, size: renderSize))
                source.draw(in: drawRect)
                UIColor.black.withAlphaComponent(CGFloat(backgroundDim)).setFill()
                cg.fill(CGRect(origin: .zero, size: renderSize))
            } else if backgroundDim > 0.01 {
                UIColor.black.withAlphaComponent(CGFloat(backgroundDim) * 0.45).setFill()
                cg.fill(CGRect(origin: .zero, size: renderSize))
            }
        }
        cachedPattern = image
        cachedPatternKey = key
        return image
    }

    private static func drawGlow(in context: CGContext, center: CGPoint, radius: CGFloat, color: UIColor) {
        let colors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) else { return }
        context.saveGState()
        context.drawRadialGradient(gradient,
                                   startCenter: center,
                                   startRadius: 0,
                                   endCenter: center,
                                   endRadius: radius,
                                   options: [.drawsAfterEndLocation])
        context.restoreGState()
    }

    private static func blurred(_ image: UIImage, radius: Double) -> UIImage? {
        guard let ciImage = CIImage(image: image) else { return image }
        let clamped = ciImage.clampedToExtent()
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return image }
        filter.setValue(clamped, forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: ciImage.extent) else { return image }
        let context = CIContext()
        guard let cgImage = context.createCGImage(output, from: ciImage.extent) else { return image }
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }

    private static func aspectFillRect(for imageSize: CGSize, in bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = max(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }
}

// MARK: - 全局外观

public enum SideLoaderUI {
    /// 应用全局导航栏 / 标签栏 / 窗口外观
    public static func applyGlobalAppearance() {
        let accent = ThemeManager.shared.primaryColor

        let navAppearance = makeNavigationBarAppearance()
        let navBar = UINavigationBar.appearance()
        navBar.standardAppearance = navAppearance
        navBar.scrollEdgeAppearance = navAppearance
        navBar.compactAppearance = navAppearance
        navBar.tintColor = accent

        let tabAppearance = makeTabBarAppearance(accent: accent)
        let tabBar = UITabBar.appearance()
        tabBar.standardAppearance = tabAppearance
        if #available(iOS 15.0, *) {
            tabBar.scrollEdgeAppearance = tabAppearance
        }
        tabBar.tintColor = accent
        tabBar.unselectedItemTintColor = UIColor.white.withAlphaComponent(0.55)

        applyAccentColor(accent)
        refreshBackgrounds()
    }

    public static func makeNavigationBarAppearance() -> UINavigationBarAppearance {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = UIColor(red: 0.06, green: 0.04, blue: 0.12, alpha: 0.35)
        appearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold)
        ]
        appearance.largeTitleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 34, weight: .heavy)
        ]
        return appearance
    }

    public static func makeTabBarAppearance(accent: UIColor) -> UITabBarAppearance {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        appearance.backgroundColor = UIColor(red: 0.07, green: 0.05, blue: 0.13, alpha: 0.72)
        appearance.shadowColor = UIColor.white.withAlphaComponent(0.08)
        let items = [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance]
        for item in items {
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
        return appearance
    }

    public static func applyAccentColor(_ color: UIColor) {
        for window in allWindows() {
            window.tintColor = color
            applyBarAppearance(in: window)
        }
    }

    /// 只返回应用自身的普通层级窗口（UIWindow.Level.normal）。
    /// 不能处理 alert 等高等级窗口：LiveContainer 内嵌 SideStore 时会在 Alert 层级加一个
    /// 透明版本信息浮窗（LC/SS 版本号），若给它铺上主题背景会盖住整个应用界面，
    /// 表现为黑屏/渐变屏只剩底部版本文字。
    private static func allWindows() -> [UIWindow] {
        var result: [UIWindow] = []
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            result.append(contentsOf: windowScene.windows.filter { $0.windowLevel == .normal })
        }
        if result.isEmpty, let keyWindow = UIApplication.alt_shared?.alt_keyWindow, keyWindow.windowLevel == .normal {
            result.append(keyWindow)
        }
        return result
    }

    private static func applyBarAppearance(in view: UIView) {
        if let bar = view as? UINavigationBar {
            let navAppearance = makeNavigationBarAppearance()
            bar.standardAppearance = navAppearance
            bar.scrollEdgeAppearance = navAppearance
            bar.compactAppearance = navAppearance
            bar.tintColor = ThemeManager.shared.primaryColor
        } else if let tabBar = view as? UITabBar {
            let tabAppearance = makeTabBarAppearance(accent: ThemeManager.shared.primaryColor)
            tabBar.standardAppearance = tabAppearance
            if #available(iOS 15.0, *) {
                tabBar.scrollEdgeAppearance = tabAppearance
            }
            tabBar.tintColor = ThemeManager.shared.primaryColor
            tabBar.unselectedItemTintColor = UIColor.white.withAlphaComponent(0.55)
        }
        for subview in view.subviews {
            applyBarAppearance(in: subview)
        }
    }

    /// 背景变化时刷新所有窗口与常见列表 / 集合视图背景
    public static func refreshBackgrounds() {
        let accent = ThemeManager.shared.primaryColor
        for window in allWindows() {
            window.tintColor = accent
            window.backgroundColor = .altBackground
            refreshViewTree(window)
        }
    }

    private static func refreshViewTree(_ view: UIView) {
        if let collectionView = view as? UICollectionView {
            collectionView.backgroundColor = .altBackground
        } else if let tableView = view as? UITableView {
            tableView.backgroundColor = .altBackground
        } else if let viewController = view.next as? UIViewController, viewController.view === view {
            let name = String(describing: type(of: viewController))
            // 跳过纯 UIViewController 壳（例如透明浮窗的根控制器），避免整屏被背景铺满
            if name != "UIViewController" &&
                !name.contains("Settings") && !name.contains("Alert") &&
                !name.contains("Navigation") && !name.contains("TabBar") &&
                !name.contains("Hosting") && !name.contains("Window")
            {
                view.backgroundColor = .altBackground
                viewController.view.backgroundColor = .altBackground
            }
        }
        for subview in view.subviews {
            refreshViewTree(subview)
        }
    }
}

// MARK: - 图片工具

extension UIImage {
    func sideLoaderResized(maxDimension: CGFloat) -> UIImage {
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

// MARK: - 十六进制颜色 / HSL

public extension UIColor {
    convenience init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if hexSanitized.hasPrefix("#") {
            hexSanitized.remove(at: hexSanitized.startIndex)
        }

        var rgbValue: UInt64 = 0
        guard Scanner(string: hexSanitized).scanHexInt64(&rgbValue) else { return nil }

        let r, g, b, a: CGFloat
        if hexSanitized.count == 6 {
            r = CGFloat((rgbValue & 0xFF0000) >> 16) / 255.0
            g = CGFloat((rgbValue & 0x00FF00) >> 8) / 255.0
            b = CGFloat(rgbValue & 0x0000FF) / 255.0
            a = 1.0
        } else if hexSanitized.count == 8 {
            r = CGFloat((rgbValue & 0xFF000000) >> 24) / 255.0
            g = CGFloat((rgbValue & 0x00FF0000) >> 16) / 255.0
            b = CGFloat((rgbValue & 0x0000FF00) >> 8) / 255.0
            a = CGFloat(rgbValue & 0x000000FF) / 255.0
        } else {
            return nil
        }

        self.init(red: r, green: g, blue: b, alpha: a)
    }

    var rgbComponents: (r: Int, g: Int, b: Int) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Int(r * 255), Int(g * 255), Int(b * 255))
    }

    var hslComponents: (h: Int, s: Int, l: Int) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)

        let maxVal = max(r, max(g, b))
        let minVal = min(r, min(g, b))
        let delta = maxVal - minVal

        var h: CGFloat = 0
        var s: CGFloat = 0
        let l: CGFloat = (maxVal + minVal) / 2.0

        if delta != 0 {
            s = l > 0.5 ? delta / (2.0 - maxVal - minVal) : delta / (maxVal + minVal)

            if maxVal == r {
                h = (g - b) / delta + (g < b ? 6 : 0)
            } else if maxVal == g {
                h = (b - r) / delta + 2
            } else {
                h = (r - g) / delta + 4
            }
            h /= 6.0
        }

        return (Int(h * 360), Int(s * 100), Int(l * 100))
    }
}
