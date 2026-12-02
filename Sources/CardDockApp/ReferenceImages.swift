import SwiftUI
import UniformTypeIdentifiers
import CardDockCore

/// Pictures are read once and kept in memory while the editor is open.
@MainActor
enum PictureCache {
    private static let cache = NSCache<NSURL, NSImage>()
    static func image(at url: URL) -> NSImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

/// The reference pictures floating in the deck editor's bottom-right corner. Swipe or use the
/// arrows to move between them, click one to enlarge it, or fold the shelf away.
struct ReferenceShelf: View {
    var images: [ReferenceImage]
    var url: (ReferenceImage) -> URL
    @Binding var index: Int
    @Binding var folded: Bool
    var enlarge: (Int) -> Void
    var remove: (ReferenceImage) -> Void
    var add: () -> Void
    @State private var hovered: UUID?
    @State private var scrolled: UUID?

    static let width: CGFloat = 270
    static let pictureHeight: CGFloat = 180

    var body: some View {
        Group {
            if folded { foldedPill } else { shelf }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: folded)
        .onChange(of: images.count) { _, count in index = min(index, max(0, count - 1)) }
    }

    private var foldedPill: some View {
        Button { folded = false } label: {
            Label("\(images.count) reference \(images.count == 1 ? "picture" : "pictures")", systemImage: "photo.on.rectangle.angled")
                .font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(DockStyle.onAccent).background(DockStyle.accent, in: Capsule())
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        }.buttonStyle(.plain).help("Show your reference pictures")
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "photo.on.rectangle.angled").foregroundStyle(DockStyle.accent)
                Text("Reference").font(.caption.weight(.semibold))
                if images.count > 1 { Text("\(index + 1) of \(images.count)").font(.caption.monospacedDigit()).foregroundStyle(DockStyle.muted) }
                Spacer()
                Button(action: add) { Image(systemName: "plus") }.buttonStyle(ResponsiveButtonStyle(radius: 5)).help("Add pictures")
                Button { folded = true } label: { Image(systemName: "chevron.down") }.buttonStyle(ResponsiveButtonStyle(radius: 5)).help("Fold the shelf away")
            }.foregroundStyle(DockStyle.muted)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(images.enumerated()), id: \.element.id) { offset, image in
                        picture(image, at: offset).frame(width: Self.width - 24, height: Self.pictureHeight).id(image.id)
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrolled)
            .frame(width: Self.width - 24, height: Self.pictureHeight)
            .onChange(of: scrolled) { _, id in if let id, let i = images.firstIndex(where: { $0.id == id }) { index = i } }
            .onChange(of: index) { _, i in
                guard images.indices.contains(i), scrolled != images[i].id else { return }
                withAnimation(.easeOut(duration: 0.25)) { scrolled = images[i].id }
            }

            HStack(spacing: 6) {
                Button { index = max(0, index - 1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(ResponsiveButtonStyle(radius: 5)).disabled(index == 0)
                Text(images.indices.contains(index) ? images[index].name : "").font(.caption).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity)
                Button { index = min(images.count - 1, index + 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(ResponsiveButtonStyle(radius: 5)).disabled(index >= images.count - 1)
            }.foregroundStyle(DockStyle.muted)
        }
        .padding(12)
        .frame(width: Self.width)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(DockStyle.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
    }

    private func picture(_ image: ReferenceImage, at offset: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            Button { enlarge(offset) } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(DockStyle.paper)
                    if let picture = PictureCache.image(at: url(image)) {
                        Image(nsImage: picture).resizable().interpolation(.high).scaledToFit().padding(4)
                    } else {
                        Label("Missing picture", systemImage: "photo.badge.exclamationmark").font(.caption).foregroundStyle(DockStyle.muted)
                    }
                    if hovered == image.id {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 13, weight: .semibold))
                            .padding(7).background(.ultraThinMaterial, in: Circle())
                    }
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Click to enlarge")
            if hovered == image.id {
                Button { remove(image) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.55)) }
                    .buttonStyle(.plain).padding(6).help("Remove this picture")
            }
        }
        .onHover { hovered = $0 ? image.id : (hovered == image.id ? nil : hovered) }
    }
}

/// A reference picture filling the editor, with zoom and arrows to the others.
struct ReferenceViewer: View {
    var images: [ReferenceImage]
    var url: (ReferenceImage) -> URL
    @Binding var index: Int?
    @State private var zoom: CGFloat = 1
    @State private var pinchBase: CGFloat?

    private var current: Int { index ?? 0 }

    var body: some View {
        ZStack {
            // Opaque enough that the editor underneath doesn't show through the picture's controls.
            Color(white: 0.07).ignoresSafeArea().onTapGesture { index = nil }
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Text(images.indices.contains(current) ? images[current].name : "").font(.headline).foregroundStyle(.white).lineLimit(1)
                    if images.count > 1 { Text("\(current + 1) of \(images.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(0.7)) }
                    Spacer()
                    Group {
                        Button { setZoom(zoom / 1.25) } label: { Image(systemName: "minus.magnifyingglass") }.keyboardShortcut("-", modifiers: .command).help("Zoom out (⌘−)")
                        Button { setZoom(1) } label: { Text(zoom == 1 ? "Fit" : "\(Int((zoom * 100).rounded()))%").font(.caption.monospacedDigit().weight(.semibold)).frame(minWidth: 38) }
                            .keyboardShortcut("0", modifiers: .command).help("Fit to the window (⌘0)")
                        Button { setZoom(zoom * 1.25) } label: { Image(systemName: "plus.magnifyingglass") }.keyboardShortcut("=", modifiers: .command).help("Zoom in (⌘+)")
                        Button { index = nil } label: { Image(systemName: "xmark") }.keyboardShortcut(.cancelAction).help("Close (Esc)")
                    }
                    .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(.white)
                }
                GeometryReader { geo in
                    if images.indices.contains(current), let picture = PictureCache.image(at: url(images[current])) {
                        let fit = fitted(picture.size, in: geo.size)
                        ScrollView([.horizontal, .vertical]) {
                            Image(nsImage: picture).resizable().interpolation(.high)
                                .frame(width: fit.width * zoom, height: fit.height * zoom)
                                .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                        }
                        .scrollIndicators(zoom > 1 ? .visible : .hidden)
                        .gesture(MagnifyGesture()
                            .onChanged { value in
                                let base = pinchBase ?? zoom
                                pinchBase = base
                                zoom = min(8, max(1, base * value.magnification))
                            }
                            .onEnded { _ in pinchBase = nil })
                        .onTapGesture(count: 2) { setZoom(zoom > 1 ? 1 : 2.5) }
                    } else {
                        Label("This picture can't be opened.", systemImage: "photo.badge.exclamationmark").foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                if images.count > 1 {
                    HStack(spacing: 14) {
                        Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 34, height: 26) }
                            .keyboardShortcut(.leftArrow, modifiers: []).disabled(current == 0)
                        Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 34, height: 26) }
                            .keyboardShortcut(.rightArrow, modifiers: []).disabled(current >= images.count - 1)
                    }
                    .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(.white)
                }
                Text("Pinch or double-click to zoom. Drag to look around when zoomed in.").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            .padding(22)
        }
        .transition(.opacity)
    }

    private func fitted(_ size: CGSize, in box: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return box }
        let scale = min(box.width / size.width, box.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    private func setZoom(_ value: CGFloat) { withAnimation(.easeOut(duration: 0.2)) { zoom = min(8, max(1, value)) } }
    private func step(_ delta: Int) {
        index = min(images.count - 1, max(0, current + delta))
        zoom = 1
    }
}
