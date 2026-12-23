//
//  SettingsWindowView.swift
//  faceid_macos
//
//  Root layout: a translucent sidebar (traffic lights, tabs, session
//  switch) beside the selected page on an opaque background.
//

import AppKit
import SwiftUI

/// A closure `onPreferenceChange` can actually consume — that API requires
/// `Value: Equatable`, which a bare closure can never be. Equality is by
/// identity (a fresh `id` per instance), so this is deliberately never
/// equal to a previous instance.
struct HeaderAction: Equatable {
    private let id = UUID()
    let perform: () -> Void

    static func == (lhs: HeaderAction, rhs: HeaderAction) -> Bool { lhs.id == rhs.id }
}

/// Lets one page (today, only Camera's "Refresh camera list") publish a
/// trailing action into the shared header without the header needing
/// to know that page's state. Switching away resolves back to `defaultValue`.
struct HeaderTrailingActionKey: PreferenceKey {
    static var defaultValue: HeaderAction? { nil }
    static func reduce(value: inout HeaderAction?, nextValue: () -> HeaderAction?) {
        value = nextValue() ?? value
    }
}

struct SettingsWindowView: View {
    let environment: AppEnvironment
    @State private var selection: SettingsTab = .general
    @State private var headerTrailingAction: HeaderAction?
    /// A page's popup is up (see SettingsPopup): fades the window out behind it.
    @State private var isPopupShown = false
    @Environment(\.dismissWindow) private var dismissWindow

    /// Defense-in-depth, not the primary gate: Settings is `.suppressed` at
    /// launch and `AppDelegate.revealSettingsWindow()` refuses to open it
    /// while onboarding is incomplete. A real user should never hit this
    /// branch, only a blank frame before `dismissWindow` closes it.
    var body: some View {
        if FaceIDMacOSSettings.shared.hasCompletedOnboarding {
            settingsContent
        } else {
            Color.clear
                .onAppear { dismissWindow(id: "settings") }
        }
    }

    private var settingsContent: some View {
        ZStack {
            VisualEffectView()
            HStack(spacing: 0) {
                SettingsSidebar(
                    selection: $selection,
                    tabs: SettingsTab.visibleTabs(includingDebug: environment.isDebugSectionRevealed),
                    pocController: environment.pocController
                )
                Rectangle()
                    .fill(SettingsMetrics.rowBorder)
                    .frame(width: 1)
                page
            }
            // Fades away behind a page's popup, leaving it alone on the window's glass.
            .opacity(isPopupShown ? SettingsMetrics.popupBackdropOpacity : 1)
            .allowsHitTesting(!isPopupShown)
            .overlayPreferenceValue(SettingsPopupKey.self) { popup in
                SettingsPopupHost(popup: popup)
            }
            .onPreferenceChange(SettingsPopupActiveKey.self) { shown in
                withAnimation(SettingsMetrics.popupAnimation) { isPopupShown = shown }
            }
        }
        // No `.clipShape`, manual stroke, or `.shadow` on the outer window —
        // deliberately: the window keeps its native background (see
        // WindowConfiguringView), so AppKit masks it to the real macOS
        // corner and draws its own edge highlight and shadow for free.
        //
        // Fills whatever size the window is (set once by
        // WindowConfiguringView) — a fixed size here combined with
        // content-size resizability made SwiftUI keep re-adding a titlebar
        // band to the window height.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .background(WindowConfigurator())
        // Cascades to every native control so nothing falls back to the
        // system accent. Only takes effect because the window can become
        // key; see WindowConfiguringView.configure.
        .tint(FaceIDMacOSTheme.accent)
        // `Window` is a singleton scene — closing it only orders the
        // NSWindow out, keeping `@State` alive, so without this it would
        // reopen on the last tab instead of General.
        .onDisappear { selection = .general }
        // Warms the camera list off the main thread, so the Camera page's
        // pickers already know device names when it first appears.
        .task { _ = await CameraDeviceCatalog.loadAvailableDevices() }
    }

    private var page: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                SettingsPageScroll(tab: selection, environment: environment)
                    .id(selection)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(SettingsMetrics.pageChangeAnimation, value: selection)
        }
        .background(SettingsMetrics.contentBackground)
        .onPreferenceChange(HeaderTrailingActionKey.self) { headerTrailingAction = $0 }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(selection.title)
                .font(SettingsMetrics.pageTitleFont)
                .foregroundStyle(SettingsMetrics.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()

            if let headerTrailingAction {
                Button(action: headerTrailingAction.perform) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SettingsMetrics.textPrimary)
                        .frame(width: SettingsMetrics.headerButtonHeight, height: SettingsMetrics.headerButtonHeight)
                        .background(SettingsMetrics.pickerPillFill, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(tr("Refresh camera list"))
                .accessibilityLabel(tr("Refresh camera list"))
            }

            // Only while Places is on — there's nothing to report otherwise.
            if environment.placesMonitor.gate != .notRequired {
                PlacesHeaderButton(placesMonitor: environment.placesMonitor) { selection = .places }
                    .transition(.opacity)
            }
        }
        .animation(SettingsMetrics.stateTransitionAnimation, value: environment.placesMonitor.gate == .notRequired)
        .padding(.horizontal, SettingsMetrics.contentHorizontalPadding)
        .frame(height: SettingsMetrics.headerHeight)
    }
}

/// One row per tab, and the session switch pinned to the bottom.
private struct SettingsSidebar: View {
    @Binding var selection: SettingsTab
    let tabs: [SettingsTab]
    let pocController: POCController

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(tabs) { tab in
                SettingsSidebarItem(tab: tab, isSelected: tab == selection) { selection = tab }
            }
            Spacer(minLength: 0)
            SessionLockButton(pocController: pocController)
        }
        .padding(.horizontal, 10)
        .padding(.top, SettingsMetrics.headerHeight)
        .padding(.bottom, 12)
        .frame(width: SettingsMetrics.sidebarWidth)
    }
}

private struct SettingsSidebarItem: View {
    let tab: SettingsTab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                badge
                Text(tab.title)
                    .font(SettingsMetrics.sidebarFont)
                    .foregroundStyle(isSelected ? .white : SettingsMetrics.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: SettingsMetrics.sidebarItemHeight)
            .background(fill, in: RoundedRectangle(cornerRadius: SettingsMetrics.sidebarItemRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var fill: Color {
        if isSelected { return FaceIDMacOSTheme.accent }
        return isHovering ? SettingsMetrics.pickerPillFill : .clear
    }

    private var badge: some View {
        Group {
            switch tab.icon {
            case .system(let name):
                Image(systemName: name)
                    .font(.system(size: 12, weight: .semibold))
            case .asset(let name):
                Image(name)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 14, height: 14)
            }
        }
        .foregroundStyle(.white)
        .frame(width: SettingsMetrics.sidebarBadgeSize, height: SettingsMetrics.sidebarBadgeSize)
        .background(tab.badgeColor.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// One page in its own vertical scroll view.
private struct SettingsPageScroll: View {
    let tab: SettingsTab
    let environment: AppEnvironment

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            pageBody
                .padding(.horizontal, SettingsMetrics.contentHorizontalPadding)
                .padding(.top, 4)
                .padding(.bottom, SettingsMetrics.pageBottomInset)
                // Without an explicit top alignment the scroll view
                // centers short pages vertically, leaving a large gap
                // between the header and the first row.
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var pageBody: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.rowSpacing) {
            switch tab {
            case .general:
                GeneralSettingsPage(
                    coordinator: environment.faceUnlockCoordinator,
                    pocController: environment.pocController,
                    permissionMonitor: environment.permissionMonitor
                )
            case .yourFace:
                YourFaceSettingsPage(environment: environment)
            case .password:
                PasswordSettingsPage(pocController: environment.pocController)
            case .camera:
                CameraSettingsPage(pocController: environment.pocController)
            case .recognition:
                RecognitionSettingsPage(
                    coordinator: environment.faceUnlockCoordinator,
                    pocController: environment.pocController
                )
            case .places:
                PlacesSettingsPage(placesMonitor: environment.placesMonitor, pocController: environment.pocController)
            case .visitors:
                VisitorsSettingsPage(pocController: environment.pocController)
            case .about:
                AboutSettingsPage(updater: environment.updater, environment: environment)
            case .debugFaceLab:
                LazyFaceLabPage()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Face Lab is deliberately hidden behind a debug gesture, so keeping its
/// Core ML pipeline alive for the app's entire background lifetime wastes a
/// substantial amount of memory. Create it only when that tab is selected and
/// release it again as soon as the user leaves.
private struct LazyFaceLabPage: View {
    @State private var controller: FaceLabController?

    var body: some View {
        Group {
            if let controller {
                FaceLabView(controller: controller)
            } else {
                ProgressView("Loading Face Lab…")
                    .frame(maxWidth: .infinity, minHeight: SettingsMetrics.emptyStateMinHeight)
                    .task {
                        // Yield once so the loading state can draw before Core ML
                        // initializes its model and Neural Engine resources.
                        await Task.yield()
                        guard !Task.isCancelled, controller == nil else { return }
                        controller = FaceLabController()
                    }
            }
        }
        .onDisappear {
            controller?.stop()
            controller = nil
        }
    }
}
