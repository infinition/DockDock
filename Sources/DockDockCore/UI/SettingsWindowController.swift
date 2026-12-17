import AppKit
import Foundation
import SwiftUI

struct SettingsRootView: View {
    @ObservedObject var store: DockStore
    @ObservedObject var localizer: Localizer
    var onAddItemsToDrawer: (Int) -> Void
    var onResetRequested: () -> Void

    @State private var selectedDrawerID: UUID?

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label(localizer.tr("settings.tab.general"), systemImage: "gearshape")
                }

            appearanceTab
                .tabItem {
                    Label(localizer.tr("settings.tab.appearance"), systemImage: "sparkles.rectangle.stack")
                }

            gesturesTab
                .tabItem {
                    Label(localizer.tr("settings.tab.gestures"), systemImage: "hand.draw")
                }

            drawersTab
                .tabItem {
                    Label(localizer.tr("settings.tab.drawers"), systemImage: "square.stack.3d.up")
                }
        }
        .padding(16)
        .frame(minWidth: 540, minHeight: 420)
        .onAppear {
            if selectedDrawerID == nil {
                selectedDrawerID = store.activeDrawer.id
            }
        }
    }

    private var generalTab: some View {
        Form {
            Picker(localizer.tr("settings.general.language"), selection: $store.settings.language) {
                Text(localizer.tr("settings.general.language_system")).tag(AppLanguage.system)
                Text(localizer.tr("settings.general.language_en")).tag(AppLanguage.en)
                Text(localizer.tr("settings.general.language_fr")).tag(AppLanguage.fr)
            }

            Toggle(localizer.tr("settings.general.launch_at_login"), isOn: $store.settings.launchAtLogin)
            Text(localizer.tr("settings.general.launch_at_login_hint"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Toggle(localizer.tr("settings.general.running_indicators"), isOn: $store.settings.showRunningIndicators)
            Toggle(localizer.tr("settings.general.drawer_bar"), isOn: $store.settings.showDrawerBar)

            Divider()

            Toggle(localizer.tr("settings.general.icloud_sync"), isOn: $store.settings.iCloudSyncEnabled)
                .disabled(!store.isICloudAvailable)
            Text(iCloudStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            HStack {
                Spacer()
                Button(role: .destructive) {
                    onResetRequested()
                } label: {
                    Text(localizer.tr("settings.general.reset_defaults"))
                }
            }
        }
        .formStyle(.grouped)
    }

    private var iCloudStatusText: String {
        if !store.isICloudAvailable {
            return localizer.tr("settings.general.icloud_sync_unavailable")
        }
        return store.isUsingICloudSync
            ? localizer.tr("settings.general.icloud_sync_active")
            : localizer.tr("settings.general.icloud_sync_local")
    }

    private var appearanceTab: some View {
        Form {
            Toggle(localizer.tr("settings.appearance.match_native_dock"), isOn: $store.settings.matchNativeDockSize)

            LabeledContent(localizer.tr("settings.appearance.icon_size")) {
                HStack(spacing: 10) {
                    Slider(value: $store.settings.iconSize, in: 32...72, step: 2)
                        .disabled(store.settings.matchNativeDockSize)
                    let displayedSize = store.settings.matchNativeDockSize
                        ? Int(NativeDockGeometry.renderedIconSize())
                        : Int(store.settings.iconSize)
                    Text(localizer.tr("settings.appearance.unit_px", displayedSize))
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            }

            Picker(localizer.tr("settings.appearance.hover_effect"), selection: $store.settings.hoverEffect) {
                Text(localizer.tr("settings.appearance.hover_effect_wave")).tag(DockHoverEffect.dockWave)
                Text(localizer.tr("settings.appearance.hover_effect_fixed")).tag(DockHoverEffect.fixedZoom)
                Text(localizer.tr("settings.appearance.hover_effect_none")).tag(DockHoverEffect.none)
            }

            LabeledContent(localizer.tr("settings.appearance.magnification_scale")) {
                HStack(spacing: 10) {
                    Slider(value: $store.settings.magnificationScale, in: 1.10...1.85, step: 0.05)
                        .disabled(store.settings.hoverEffect == .none)
                    Text(localizer.tr("settings.appearance.unit_scale", store.settings.magnificationScale))
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            }

            LabeledContent(localizer.tr("settings.appearance.glass_clarity")) {
                HStack(spacing: 10) {
                    Slider(value: $store.settings.glassClarity, in: 0.0...1.0, step: 0.02)
                    Text(localizer.tr("settings.appearance.unit_percent", Int(round(store.settings.glassClarity * 100))))
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            }
            Text(localizer.tr("settings.appearance.glass_clarity_hint"))
                .font(.caption)
                .foregroundStyle(.secondary)

            LabeledContent(localizer.tr("settings.appearance.gap_above_dock")) {
                HStack(spacing: 10) {
                    Slider(value: $store.settings.gapAboveNativeDock, in: 2...32, step: 1)
                    Text(localizer.tr("settings.appearance.unit_px", Int(store.settings.gapAboveNativeDock)))
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var gesturesTab: some View {
        Form {
            Section(localizer.tr("settings.gestures.howto_title")) {
                Text(localizer.tr("settings.gestures.howto_body"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                Toggle(localizer.tr("settings.gestures.auto_hide"), isOn: $store.settings.autoHideOnMouseLeave)

                LabeledContent(localizer.tr("settings.gestures.hide_delay")) {
                    HStack(spacing: 10) {
                        Slider(value: $store.settings.hideDelay, in: 0.15...2.50, step: 0.05)
                            .disabled(!store.settings.autoHideOnMouseLeave)
                        Text(localizer.tr("settings.gestures.unit_seconds", store.settings.hideDelay))
                            .monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                }

                LabeledContent(localizer.tr("settings.gestures.vertical_threshold")) {
                    HStack(spacing: 10) {
                        Slider(value: $store.settings.verticalScrollThreshold, in: 6...60, step: 2)
                        Text(localizer.tr("settings.gestures.unit_points", Int(store.settings.verticalScrollThreshold)))
                            .monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                }

                LabeledContent(localizer.tr("settings.gestures.horizontal_threshold")) {
                    HStack(spacing: 10) {
                        Slider(value: $store.settings.horizontalScrollThreshold, in: 12...100, step: 2)
                        Text(localizer.tr("settings.gestures.unit_points", Int(store.settings.horizontalScrollThreshold)))
                            .monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                }

                LabeledContent(localizer.tr("settings.gestures.background_app_picker_horizontal_threshold")) {
                    HStack(spacing: 10) {
                        Slider(value: $store.settings.backgroundAppPickerHorizontalThreshold, in: 12...140, step: 2)
                            .disabled(!store.settings.scrollDownToShowDesktop || !store.settings.scrollDownToSelectBackgroundApp)
                        Text(localizer.tr("settings.gestures.unit_points", Int(store.settings.backgroundAppPickerHorizontalThreshold)))
                            .monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                }

                Toggle(localizer.tr("settings.gestures.natural_horizontal"), isOn: $store.settings.naturalHorizontalSwipe)
                Toggle(localizer.tr("settings.gestures.invert_vertical"), isOn: $store.settings.invertVerticalReveal)

                Divider()

                Toggle(localizer.tr("settings.gestures.haptic_enabled"), isOn: $store.settings.hapticFeedbackEnabled)
                Picker(localizer.tr("settings.gestures.haptic_intensity"), selection: $store.settings.hapticIntensity) {
                    Text(localizer.tr("settings.gestures.haptic_light")).tag(HapticIntensity.light)
                    Text(localizer.tr("settings.gestures.haptic_medium")).tag(HapticIntensity.medium)
                    Text(localizer.tr("settings.gestures.haptic_strong")).tag(HapticIntensity.strong)
                }
                .disabled(!store.settings.hapticFeedbackEnabled)
                .onChange(of: store.settings.hapticIntensity) { _, newValue in
                    if store.settings.hapticFeedbackEnabled {
                        HapticFeedback.preview(intensity: newValue)
                    }
                }

                Divider()

                Toggle(localizer.tr("settings.gestures.scroll_down_show_desktop"), isOn: $store.settings.scrollDownToShowDesktop)
                Text(localizer.tr("settings.gestures.scroll_down_show_desktop_hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle(localizer.tr("settings.gestures.scroll_down_select_background_app"), isOn: $store.settings.scrollDownToSelectBackgroundApp)
                    .disabled(!store.settings.scrollDownToShowDesktop)
                Text(localizer.tr("settings.gestures.scroll_down_select_background_app_hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle(localizer.tr("settings.gestures.confirm_background_app_swipe_down"), isOn: $store.settings.confirmBackgroundAppOnSwipeDown)
                    .disabled(!store.settings.scrollDownToShowDesktop || !store.settings.scrollDownToSelectBackgroundApp)

                Picker(localizer.tr("settings.gestures.background_app_picker_style"), selection: $store.settings.backgroundAppPickerStyle) {
                    Text(localizer.tr("settings.gestures.background_app_picker_focused_card"))
                        .tag(BackgroundAppPickerStyle.focusedCard)
                    Text(localizer.tr("settings.gestures.background_app_picker_horizontal_bar"))
                        .tag(BackgroundAppPickerStyle.horizontalBar)
                }
                .pickerStyle(.segmented)
                .disabled(!store.settings.scrollDownToShowDesktop || !store.settings.scrollDownToSelectBackgroundApp)

                Toggle(localizer.tr("settings.gestures.scroll_up_fill_window"), isOn: $store.settings.scrollUpAgainToFillWindow)
                Text(localizer.tr("settings.gestures.scroll_up_fill_window_hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle(localizer.tr("settings.gestures.scroll_up_toggle_fullscreen"), isOn: $store.settings.scrollUpToggleFullscreenWhenFilled)
                    .disabled(!store.settings.scrollUpAgainToFillWindow)
                Text(localizer.tr("settings.gestures.scroll_up_toggle_fullscreen_hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if store.settings.scrollUpAgainToFillWindow || store.settings.scrollDownToShowDesktop {
                    HStack(spacing: 8) {
                        Image(systemName: WindowFitter.isAccessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(WindowFitter.isAccessibilityGranted ? .green : .orange)
                        Text(localizer.tr(WindowFitter.isAccessibilityGranted
                            ? "settings.gestures.accessibility_granted"
                            : "settings.gestures.accessibility_missing"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !WindowFitter.isAccessibilityGranted {
                            Button(localizer.tr("settings.gestures.open_accessibility")) {
                                WindowFitter.requestAccessibilityPrompt()
                                WindowFitter.openAccessibilitySettings()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var drawersTab: some View {
        HSplitView {
            VStack(spacing: 8) {
                List(selection: $selectedDrawerID) {
                    ForEach(store.drawers) { drawer in
                        HStack {
                            Text(drawer.name)
                                .lineLimit(1)
                            Spacer()
                            Text("\(drawer.items.count)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(drawer.id)
                    }
                }
                .listStyle(.inset)

                HStack(spacing: 6) {
                    Button {
                        let created = store.addDrawer(name: "")
                        selectedDrawerID = created.id
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help(localizer.tr("settings.drawers.add_drawer"))

                    if let idx = selectedDrawerIndex {
                        Button {
                            store.moveDrawer(from: idx, to: idx - 1)
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .disabled(idx <= 0)
                        .help(localizer.tr("settings.drawers.move_up"))

                        Button {
                            store.moveDrawer(from: idx, to: idx + 1)
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .disabled(idx >= store.drawers.count - 1)
                        .help(localizer.tr("settings.drawers.move_down"))

                        Spacer()

                        Button(role: .destructive) {
                            let id = store.drawers[idx].id
                            store.deleteDrawer(id: id)
                            selectedDrawerID = store.drawers.first?.id
                        } label: {
                            Image(systemName: "trash")
                        }
                        .disabled(store.drawers.count <= 1)
                        .help(localizer.tr("settings.drawers.delete_drawer"))
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
            .frame(minWidth: 170, idealWidth: 190, maxWidth: 240)

            drawerDetailView
                .frame(minWidth: 310, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selectedDrawerIndex: Int? {
        guard let id = selectedDrawerID else { return nil }
        return store.drawers.firstIndex(where: { $0.id == id })
    }

    @ViewBuilder
    private var drawerDetailView: some View {
        if let idx = selectedDrawerIndex {
            let drawer = store.drawers[idx]
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField(
                        localizer.tr("settings.drawers.rename_placeholder"),
                        text: Binding(
                            get: { store.drawers.indices.contains(idx) ? store.drawers[idx].name : "" },
                            set: { newValue in
                                if store.drawers.indices.contains(idx) {
                                    store.drawers[idx].name = newValue
                                }
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)

                    Button(localizer.tr("settings.drawers.add_items")) {
                        onAddItemsToDrawer(idx)
                    }
                }

                if drawer.items.isEmpty {
                    VStack {
                        Spacer()
                        Text(localizer.tr("settings.drawers.empty_items"))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    List {
                        ForEach(drawer.items) { item in
                            HStack(spacing: 8) {
                                Image(nsImage: IconCache.shared.icon(forPath: item.path))
                                    .resizable()
                                    .frame(width: 22, height: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.displayName)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                    Text(item.path)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Button {
                                    store.removeItem(id: item.id, fromDrawerAt: idx)
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .help(localizer.tr("settings.drawers.remove_item"))
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .listStyle(.inset)
                }
            }
            .padding(12)
        } else {
            VStack {
                Text(localizer.tr("settings.drawers.select_hint"))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

@MainActor
public final class SettingsWindowController: NSWindowController {
    private let store: DockStore
    private let localizer: Localizer
    private let onAddItemsToDrawer: (Int) -> Void
    private let onResetRequested: () -> Void

    public init(
        store: DockStore,
        localizer: Localizer = .shared,
        onAddItemsToDrawer: @escaping (Int) -> Void,
        onResetRequested: @escaping () -> Void
    ) {
        self.store = store
        self.localizer = localizer
        self.onAddItemsToDrawer = onAddItemsToDrawer
        self.onResetRequested = onResetRequested

        let root = SettingsRootView(
            store: store,
            localizer: localizer,
            onAddItemsToDrawer: onAddItemsToDrawer,
            onResetRequested: onResetRequested
        )
        let hosting = NSHostingController(rootView: root)
        let win = NSWindow(contentViewController: hosting)
        win.title = localizer.tr("settings.title")
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.setContentSize(NSSize(width: 580, height: 440))
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func showWindowAndActivate() {
        window?.title = localizer.tr("settings.title")
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
