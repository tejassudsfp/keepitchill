import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Composite components built from the design system (DesignSystem.swift).

// MARK: - Icons

@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for path: String) -> NSImage {
        if let cached = cache[path] { return cached }
        // Files that no longer exist (or demo data) get the generic icon for their type.
        let image = FileManager.default.fileExists(atPath: path)
            ? NSWorkspace.shared.icon(forFile: path)
            : NSWorkspace.shared.icon(for: UTType(filenameExtension: (path as NSString).pathExtension) ?? .data)
        if cache.count > 400 { cache.removeAll() }
        cache[path] = image
        return image
    }
}

/// Real Finder icon for a path, or a neutral tile with a symbol for things without one (CLI tools, daemons).
struct FileIcon: View {
    let path: String?
    var fallback = "gearshape"
    var size: CGFloat = 22

    var body: some View {
        if let path {
            Image(nsImage: IconCache.icon(for: path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            IconTile(symbol: fallback, color: DS.text3, size: size)
        }
    }
}

// MARK: - Overlays

struct ConfirmOverlay: View {
    let confirmation: Confirmation
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .contentShape(Rectangle())
                .onTapGesture(perform: onCancel)
            VStack(alignment: .leading, spacing: DS.Space.m) {
                HStack(spacing: 10) {
                    IconTile(symbol: confirmation.destructive ? "trash" : "questionmark",
                             color: confirmation.destructive ? DS.bad : DS.accent, size: 32)
                    Text(confirmation.title)
                        .font(.dsTitle)
                        .foregroundStyle(DS.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(confirmation.message)
                    .font(.dsBody)
                    .foregroundStyle(DS.text2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: DS.Space.s) {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .buttonStyle(.ds(.secondary))
                        .keyboardShortcut(.cancelAction)
                    Button(confirmation.confirmLabel, action: onConfirm)
                        .buttonStyle(.ds(confirmation.destructive ? .danger : .primary))
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.top, 2)
            }
            .padding(18)
            .frame(width: 320)
            .background(DS.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.line))
            .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
        }
    }
}

struct ToastView: View {
    let toast: Toast
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DS.good)
            Text(toast.message)
                .font(.dsBodyMedium)
                .foregroundStyle(DS.text)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let label = toast.actionLabel, let action = toast.action {
                Button(label) { dismiss(); action() }
                    .buttonStyle(.ds(.ghost))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(DS.thumb, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).strokeBorder(DS.line))
        .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
        .padding(12)
        .onTapGesture(perform: dismiss)
    }
}

/// Tells the store when the menu bar window is actually on screen, so heavy sampling only runs while you look.
struct WindowVisibilityObserver: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ObserverView, context: Context) { view.onChange = onChange }

    final class ObserverView: NSView {
        var onChange: (@MainActor (Bool) -> Void)?
        private var tokens: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tokens.forEach { NotificationCenter.default.removeObserver($0) }
            tokens = []
            guard let window else { return }
            let center = NotificationCenter.default
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification] {
                tokens.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                })
            }
            report()
        }

        private func report() {
            guard let window else { return }
            onChange?(window.isVisible && window.occlusionState.contains(.visible))
        }

        deinit { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
    }
}
