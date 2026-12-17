import SwiftUI

struct AppearanceSettingsView: View {
    @Bindable var preferences: PreferencesManager
    let dockManager: DockManager

    @State private var previewHoverX: CGFloat?

    var body: some View {
        Form {
            Section {
                DockAppearancePreview(
                    preferences: preferences,
                    dockManager: dockManager,
                    hoverX: $previewHoverX
                )
            } header: {
                Text("Preview")
            }

            Section {
                LabeledContent("Icon size") {
                    HStack(spacing: 10) {
                        Slider(value: $preferences.iconSize, in: 24...96, step: 2)
                            .frame(width: 210)
                        Text("\(Int(preferences.iconSize)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                LabeledContent("Icon spacing") {
                    HStack(spacing: 10) {
                        Slider(value: $preferences.iconSpacing, in: 2...14, step: 1)
                            .frame(width: 210)
                        Text("\(Int(preferences.iconSpacing)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                LabeledContent("Screen-edge margin") {
                    HStack(spacing: 10) {
                        Slider(value: $preferences.screenEdgeMargin, in: 0...20, step: 1)
                            .frame(width: 210)
                        Text("\(Int(preferences.screenEdgeMargin)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            } header: {
                Text("Size & Spacing")
            }

            Section {
                Toggle("Magnification", isOn: $preferences.magnificationEnabled)

                if preferences.magnificationEnabled {
                    LabeledContent("Magnification intensity") {
                        HStack(spacing: 10) {
                            Slider(value: $preferences.magnificationIntensity, in: 0.10...1.0, step: 0.05)
                                .frame(width: 210)
                            Text("\(Int((preferences.magnificationIntensity * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }
            } header: {
                Text("Magnification")
            }

            Section {
                Picker("Background style", selection: $preferences.backgroundStyle) {
                    ForEach(DockBackgroundStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }

                LabeledContent("Background opacity") {
                    HStack(spacing: 10) {
                        Slider(value: $preferences.backgroundOpacity, in: 0.35...1.0, step: 0.05)
                            .frame(width: 210)
                        Text("\(Int((preferences.backgroundOpacity * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                Toggle("Show running application indicators", isOn: $preferences.showRunningIndicators)
                Toggle("Show application names on hover", isOn: $preferences.showHoverLabels)
            } header: {
                Text("Backdrop & Indicators")
            }
        }
        .formStyle(.grouped)
    }
}

private struct DockAppearancePreview: View {
    let preferences: PreferencesManager
    let dockManager: DockManager
    @Binding var hoverX: CGFloat?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let sampleItems = Array(dockManager.pinnedItems.prefix(6))
        let previewBaseSize = min(44, max(28, CGFloat(preferences.iconSize) * 0.72))
        let previewSpacing = max(3, CGFloat(preferences.iconSpacing) * 0.8)
        let stride = previewBaseSize + previewSpacing
        let scales = MagnificationCalculator.scales(
            itemCount: sampleItems.count,
            hoveredPosition: hoverX.map { $0 - 10 },
            baseStride: stride,
            intensity: preferences.magnificationIntensity,
            isEnabled: preferences.effectiveMagnificationEnabled
        )
        let thickness = previewBaseSize + 18
        let corner = DockLayoutMetrics.cornerRadius(for: thickness)

        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.14, green: 0.20, blue: 0.32), Color(red: 0.09, green: 0.13, blue: 0.22)]
                    : [Color(red: 0.72, green: 0.84, blue: 0.96), Color(red: 0.56, green: 0.74, blue: 0.92)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack {
                Spacer()
                ZStack {
                    DockBackgroundView(
                        style: preferences.backgroundStyle,
                        cornerRadius: corner,
                        opacity: preferences.backgroundOpacity,
                        reduceTransparency: preferences.effectiveReduceTransparency
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.20) : Color.black.opacity(0.10),
                                lineWidth: 0.75
                            )
                    }
                    .frame(height: thickness)

                    HStack(alignment: .bottom, spacing: previewSpacing) {
                        ForEach(Array(sampleItems.enumerated()), id: \.element.id) { index, item in
                            let scale = index < scales.count ? scales[index] : 1.0
                            let size = previewBaseSize * scale
                            VStack(spacing: 2.5) {
                                Image(nsImage: dockManager.applicationManager.icon(for: item, targetPointSize: 64))
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: size, height: size)
                                Circle()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.85) : Color.black.opacity(0.75))
                                    .frame(width: 3.5, height: 3.5)
                                    .opacity(dockManager.isRunning(item) && preferences.showRunningIndicators ? 1 : 0)
                            }
                            .frame(width: size, height: previewBaseSize + 6, alignment: .bottom)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .fixedSize()
                .coordinateSpace(name: "previewPill")
                .onContinuousHover(coordinateSpace: .named("previewPill")) { phase in
                    switch phase {
                    case .active(let loc):
                        withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.82)) {
                            hoverX = loc.x
                        }
                    case .ended:
                        withAnimation(.easeOut(duration: 0.16)) {
                            hoverX = nil
                        }
                    }
                }
                .padding(.bottom, max(4, CGFloat(preferences.screenEdgeMargin) * 0.7))
            }
        }
        .frame(height: 112)
        .frame(maxWidth: .infinity)
    }
}
