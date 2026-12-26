//
//  ThemePickerView.swift
//  SideStore
//
//  Created by Magesh K on 9/8/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import SwiftUI

private extension Color {
    static let settingsRowBackground = Color.white.opacity(0.15)
    static let settingsDivider = Color.white.opacity(0.15)
}

struct ThemePickerView: View {
    @ObservedObject private var themeManager = ThemeManager.shared
    @State private var selectedColor: Color = Color(uiColor: ThemeManager.shared.primaryColor)
    @State private var showingPhotoPicker = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Section 1: LIVE INTERFACE PREVIEW
                previewSection

                // Section 2: BACKGROUND IMAGE & EFFECTS
                backgroundSection

                // Section 3: FULL SPECTRUM COLOR WHEEL & SELECTION
                #if !os(tvOS)
                colorWheelSection
                #endif

                // Section 3: PRESET THEME PALETTES
                presetsSection

                // Section 4: PRECISE COLOR METRICS
                metricsSection

                // Section 5: RESET BUTTON
                resetButtonSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .background(Color(uiColor: .settingsBackground).ignoresSafeArea())
        .navigationTitle("Appearance & Background")
        #if !os(tvOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            selectedColor = Color(uiColor: themeManager.primaryColor)
        }
        .sheet(isPresented: $showingPhotoPicker) {
            SideLoaderPhotoPicker { image in
                showingPhotoPicker = false
                if let image = image {
                    themeManager.setBackgroundImage(image)
                }
            }
        }
    }

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("BACKGROUND & EFFECTS")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.6))
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                Toggle(isOn: Binding(
                    get: { themeManager.useCustomBackground },
                    set: { themeManager.useCustomBackground = $0 }
                )) {
                    Label("Enable Custom Background", systemImage: "photo.on.rectangle.angled")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                }
                .tint(Color(uiColor: themeManager.primaryColor))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(Color.settingsDivider).frame(height: 0.5).padding(.horizontal, 16)

                SwiftUI.Button(action: { showingPhotoPicker = true }) {
                    HStack {
                        Label(themeManager.backgroundImage == nil ? "Choose Background Photo" : "Change Background Photo", systemImage: "photo.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.white.opacity(0.4))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }

                if themeManager.backgroundImage != nil {
                    Rectangle().fill(Color.settingsDivider).frame(height: 0.5).padding(.horizontal, 16)

                    SwiftUI.Button(role: .destructive, action: { themeManager.removeBackgroundImage() }) {
                        HStack {
                            Label("Remove Background Photo", systemImage: "trash.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.red)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }

                Rectangle().fill(Color.settingsDivider).frame(height: 0.5).padding(.horizontal, 16)

                sliderRow(icon: "drop.fill", title: "Background Blur", value: Binding(
                    get: { themeManager.backgroundBlur },
                    set: { themeManager.backgroundBlur = $0 }
                ), range: 0...20)

                Rectangle().fill(Color.settingsDivider).frame(height: 0.5).padding(.horizontal, 16)

                sliderRow(icon: "circle.lefthalf.filled", title: "Background Dim", value: Binding(
                    get: { themeManager.backgroundDim },
                    set: { themeManager.backgroundDim = $0 }
                ), range: 0...0.75)
            }
            .background(Color.settingsRowBackground)
            .cornerRadius(16)

            Text("背景会实时应用到所有页面；在不选择图片时默认使用 Side Loader 极光渐变背景。")
                .font(.system(size: 12))
                .foregroundColor(Color.white.opacity(0.55))
                .padding(.horizontal, 16)
        }
    }

    private func sliderRow(icon: String, title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Text(String(format: range.upperBound <= 1 ? "%.2f" : "%.0f", value.wrappedValue))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.65))
            }
            Slider(value: value, in: range)
                .tint(Color(uiColor: themeManager.primaryColor))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LIVE INTERFACE PREVIEW")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.6))
                .padding(.horizontal, 16)
            
            VStack(spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Side Loader")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                        Text("v1.0.0 • Installed")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.6))
                    }
                    Spacer()
                    
                    // Mock Pill Button
                    Text("7 DAYS")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(selectedColor)
                        .cornerRadius(16)
                }
                
                // Mock Progress Bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.2))
                        RoundedRectangle(cornerRadius: 4)
                            .fill(selectedColor)
                            .frame(width: geo.size.width * 0.7)
                    }
                }
                .frame(height: 6)
                
                HStack {
                    Text("Active Theme Accent")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.7))
                    Spacer()
                    Circle()
                        .fill(selectedColor)
                        .frame(width: 14, height: 14)
                }
            }
            .padding(16)
            .background(Color.settingsRowBackground)
            .cornerRadius(14)
        }
    }

    #if !os(tvOS)
    private var colorWheelSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("COLOR SELECTION & WHEEL")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.6))
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                HStack {
                    Label("Theme Accent Color", systemImage: "paintpalette.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    ColorPicker("", selection: $selectedColor, supportsOpacity: false)
                        .labelsHidden()
                        .onChange(of: selectedColor) { newColor in
                            let uiColor = UIColor(newColor)
                            themeManager.primaryColor = uiColor
                        }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color.settingsRowBackground)
            .cornerRadius(14)
        }
    }
    #endif

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PRESET THEMES")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.6))
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                let presets = ThemePreset.presets
                ForEach(0..<presets.count, id: \.self) { index in
                    let preset = presets[index]
                    presetRow(preset: preset, isLast: index == presets.count - 1)
                }
            }
            .background(Color.settingsRowBackground)
            .cornerRadius(14)
        }
    }

    private func presetRow(preset: ThemePreset, isLast: Bool) -> some View {
        VStack(spacing: 0) {
            SwiftUI.Button(action: {
                let uiColor = preset.color
                selectedColor = Color(uiColor: uiColor)
                themeManager.primaryColor = uiColor
            }) {
                HStack {
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Color(uiColor: preset.color))
                    Circle()
                        .fill(Color(uiColor: preset.color))
                        .frame(width: 24, height: 24)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.3), lineWidth: 1)
                        )

                    Text(preset.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.leading, 8)

                    Spacer()

                    Text(preset.hex)
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.6))

                    if isPresetSelected(preset) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(selectedColor)
                            .padding(.leading, 8)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }

            if !isLast {
                Rectangle()
                    .fill(Color.settingsDivider)
                    .frame(height: 0.5)
                    .padding(.horizontal, 16)
            }
        }
    }

    private var metricsSection: some View {
        let uiColor = UIColor(selectedColor)
        let rgb = uiColor.rgbComponents
        let hsl = uiColor.hslComponents

        return VStack(alignment: .leading, spacing: 8) {
            Text("PRECISE COLOR METRICS")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.6))
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                metricRow(label: "HEX Code", value: uiColor.hexString)
                Rectangle().fill(Color.settingsDivider).frame(height: 0.5).padding(.horizontal, 16)
                metricRow(label: "RGB Format", value: "R: \(rgb.r)  G: \(rgb.g)  B: \(rgb.b)")
                Rectangle().fill(Color.settingsDivider).frame(height: 0.5).padding(.horizontal, 16)
                metricRow(label: "HSL Format", value: "H: \(hsl.h)°  S: \(hsl.s)%  L: \(hsl.l)%")
            }
            .background(Color.settingsRowBackground)
            .cornerRadius(14)
        }
    }

    private var resetButtonSection: some View {
        SwiftUI.Button(action: {
            themeManager.resetToDefault()
            selectedColor = Color(uiColor: themeManager.primaryColor)
        }) {
            HStack {
                Spacer()
                Label("Reset Theme Color", systemImage: "arrow.counterclockwise")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.red)
                Spacer()
            }
            .padding(.vertical, 14)
            .background(Color.settingsRowBackground)
            .cornerRadius(14)
        }
    }

    private func isPresetSelected(_ preset: ThemePreset) -> Bool {
        return themeManager.primaryColor.hexString.uppercased() == preset.hex.uppercased()
    }

    private func metricRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Color.white.opacity(0.8))
            Spacer()
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
