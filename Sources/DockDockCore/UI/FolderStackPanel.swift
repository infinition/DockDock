import AppKit
import Foundation
import SwiftUI

public struct FolderEntry: Identifiable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let isDirectory: Bool

    public init(url: URL, name: String, isDirectory: Bool) {
        self.id = url.path
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
    }
}

@MainActor
public final class FolderStackViewModel: ObservableObject {
    @Published public private(set) var currentURL: URL
    @Published public private(set) var historyStack: [URL] = []
    @Published public private(set) var entries: [FolderEntry] = []
    @Published public private(set) var loadFailed = false

    public var onOpenEntry: ((URL) -> Void)?
    public var onOpenInFinder: ((URL) -> Void)?

    public init(rootURL: URL) {
        self.currentURL = rootURL
        loadCurrentFolder()
    }

    public var canGoBack: Bool {
        !historyStack.isEmpty
    }

    public var currentTitle: String {
        FileManager.default.displayName(atPath: currentURL.path)
    }

    public func drillInto(_ folderURL: URL) {
        historyStack.append(currentURL)
        currentURL = folderURL
        loadCurrentFolder()
    }

    public func goBack() {
        guard let prev = historyStack.popLast() else { return }
        currentURL = prev
        loadCurrentFolder()
    }

    public func loadCurrentFolder() {
        loadFailed = false
        do {
            let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .localizedNameKey]
            let raw = try FileManager.default.contentsOfDirectory(
                at: currentURL,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            )
            let mapped: [FolderEntry] = raw.map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                let isPkg = values?.isPackage ?? false
                let isDir = (values?.isDirectory ?? false) && !isPkg
                let name = values?.localizedName ?? url.lastPathComponent
                return FolderEntry(url: url, name: name, isDirectory: isDir)
            }
            entries = mapped.sorted { a, b in
                if a.isDirectory != b.isDirectory {
                    return a.isDirectory && !b.isDirectory
                }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        } catch {
            entries = []
            loadFailed = true
        }
    }
}

struct FolderStackContentView: View {
    @ObservedObject var viewModel: FolderStackViewModel
    @ObservedObject var localizer: Localizer
    let glassClarity: CGFloat

    private let columns = [
        GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 10)
    ]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.35)
            contentArea
        }
        .frame(width: 420, height: 340)
        .background(GlassBackdropRepresentable(cornerRadius: 18, glassClarity: glassClarity))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            if viewModel.canGoBack {
                Button {
                    viewModel.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help(localizer.tr("folder.back"))
            }

            Text(viewModel.currentTitle)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)

            Text(localizer.trPlural(
                one: "drawer.item_count_one",
                other: "drawer.item_count_other",
                count: viewModel.entries.count
            ))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                viewModel.onOpenInFinder?(viewModel.currentURL)
            } label: {
                HStack(spacing: 4) {
                    Text(localizer.tr("folder.open_in_finder"))
                        .font(.system(size: 11.5, weight: .medium))
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11))
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var contentArea: some View {
        if viewModel.loadFailed {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                Text(localizer.tr("folder.error_unreadable"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.entries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                Text(localizer.tr("folder.empty"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(viewModel.entries) { entry in
                        FolderEntryCell(entry: entry) {
                            if entry.isDirectory {
                                viewModel.drillInto(entry.url)
                            } else {
                                viewModel.onOpenEntry?(entry.url)
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
    }
}

private struct FolderEntryCell: View {
    let entry: FolderEntry
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(nsImage: IconCache.shared.icon(forPath: entry.url.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)

                Text(entry.name)
                    .font(.system(size: 11))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 28, alignment: .top)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.10) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct GlassBackdropRepresentable: NSViewRepresentable {
    let cornerRadius: CGFloat
    let glassClarity: CGFloat

    func makeNSView(context: Context) -> GlassBackdropView {
        GlassBackdropView(cornerRadius: cornerRadius, glassClarity: glassClarity)
    }

    func updateNSView(_ nsView: GlassBackdropView, context: Context) {
        nsView.cornerRadius = cornerRadius
        nsView.glassClarity = glassClarity
    }
}

@MainActor
public final class FolderStackPanelController {
    private var panel: NSPanel?
    public var onDismiss: (() -> Void)?

    public var isVisible: Bool {
        panel?.isVisible ?? false
    }

    public var panelFrame: CGRect? {
        guard let panel, panel.isVisible else { return nil }
        return panel.frame
    }

    public init() {}

    public func show(
        folderURL: URL,
        anchoredAbove anchorRect: CGRect,
        on screen: NSScreen,
        glassClarity: CGFloat = 0.92,
        localizer: Localizer = .shared,
        onOpenEntry: @escaping (URL) -> Void,
        onOpenInFinder: @escaping (URL) -> Void
    ) {
        dismiss()

        let vm = FolderStackViewModel(rootURL: folderURL)
        vm.onOpenEntry = { [weak self] url in
            self?.dismiss()
            onOpenEntry(url)
        }
        vm.onOpenInFinder = { [weak self] url in
            self?.dismiss()
            onOpenInFinder(url)
        }

        let contentView = FolderStackContentView(viewModel: vm, localizer: localizer, glassClarity: glassClarity)
        let hosting = NSHostingView(rootView: contentView)
        let size = NSSize(width: 420, height: 340)

        let screenFrame = screen.visibleFrame
        let x = min(
            max(screenFrame.minX + 12, anchorRect.midX - size.width / 2),
            screenFrame.maxX - size.width - 12
        )
        let y = min(anchorRect.maxY + 14, screenFrame.maxY - size.height - 12)

        let win = NSPanel(
            contentRect: NSRect(x: round(x), y: round(y), width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        win.isFloatingPanel = true
        win.level = .popUpMenu
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.contentView = hosting
        win.alphaValue = 0

        panel = win
        win.orderFrontRegardless()
        OverlaySpaceManager.shared.attach(win)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            win.animator().alphaValue = 1
        }
    }

    public func reassertVisibilityAfterSpaceChange() {
        guard let win = panel, win.isVisible else { return }
        win.orderFrontRegardless()
        OverlaySpaceManager.shared.attach(win)
    }

    public func dismiss() {
        guard let win = panel else { return }
        panel = nil
        OverlaySpaceManager.shared.detach(win)
        win.orderOut(nil)
        onDismiss?()
    }
}
