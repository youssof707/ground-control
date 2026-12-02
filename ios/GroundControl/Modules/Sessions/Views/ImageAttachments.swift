import PhotosUI
import Inject
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ImageAttachmentIntake {
    @Binding var images: [PendingImage]
    @Binding var importing: Int
    let error: Binding<String?>

    var remaining: Int {
        max(PendingImage.maxCount - images.count - importing, 0)
    }

    var busy: Bool { importing > 0 }

    func loadPhotos(_ items: [PhotosPickerItem]) {
        let items = Array(items.prefix(remaining))
        importing += items.count
        Task {
            var loaded: [Data] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) { loaded.append(data) }
            }
            importing -= items.count
            add(loaded, expected: items.count)
        }
    }

    func add(_ data: [Data], expected: Int? = nil) {
        guard !data.isEmpty else {
            if (expected ?? 0) > 0 { error.wrappedValue = "Couldn't read that image." }
            return
        }
        let room = remaining
        let accepted = Array(data.prefix(room))
        let overflow = data.count > room
        let missing = (expected ?? data.count) > data.count
        guard !accepted.isEmpty else {
            error.wrappedValue = "You can attach up to \(PendingImage.maxCount) images."
            return
        }
        importing += accepted.count
        Task {
            var made: [PendingImage] = []
            for item in accepted {
                if let image = await PendingImage.make(from: item) { made.append(image) }
            }
            importing -= accepted.count
            images.append(contentsOf: made)
            if made.count < accepted.count || missing {
                error.wrappedValue = "Couldn't read that image."
            } else if overflow {
                error.wrappedValue = "You can attach up to \(PendingImage.maxCount) images."
            } else {
                GHaptics.light()
            }
        }
    }

    static func read(_ url: URL) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }
}

struct ImageAttachMenu: View {
    let intake: ImageAttachmentIntake
    @State private var pickingPhotos = false
    @State private var pickingFiles = false
    @State private var photoSelection: [PhotosPickerItem] = []

    @ObserveInjection var inject
    var body: some View {
        Menu {
            Button {
                pickingPhotos = true
            } label: {
                Label("Photo Library", systemImage: GSymbol.photos)
            }
            Button {
                pickingFiles = true
            } label: {
                Label("Choose File", systemImage: GSymbol.folder)
            }
            PasteButton(payloadType: PastedImage.self) { pasted in
                intake.add(pasted.map(\.data))
            }
        } label: {
            GIcon(GSymbol.paperclip, size: 14)
                .foregroundStyle(intake.remaining == 0 ? Theme.Color.textFaint : Theme.Color.textDim)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        } primaryAction: {
            pickingPhotos = true
        }
        .disabled(intake.remaining == 0)
        .accessibilityLabel("Attach images")
        .accessibilityHint("Opens your photos. Touch and hold for files or paste.")
        .photosPicker(
            isPresented: $pickingPhotos,
            selection: $photoSelection,
            maxSelectionCount: max(intake.remaining, 1),
            matching: .images
        )
        .fileImporter(isPresented: $pickingFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            intake.add(urls.compactMap(ImageAttachmentIntake.read))
        }
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            photoSelection = []
            intake.loadPhotos(items)
        }
        .enableInjection()
    }
}

struct ImageAttachmentStrip: View {
    @Binding var images: [PendingImage]
    let importing: Int
    var insets = EdgeInsets(top: 10, leading: 10, bottom: 2, trailing: 10)

    @ObserveInjection var inject
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.s2) {
                ForEach(images) { image in
                    thumbnail(image)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
                ForEach(0..<importing, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Theme.Radius.button)
                        .fill(Theme.Color.surfaceHi)
                        .frame(width: 56, height: 56)
                        .overlay { GSpinner(size: 13) }
                        .transition(.opacity)
                }
            }
            .padding(insets)
        }
        .scrollIndicators(.hidden)
        .enableInjection()
    }

    private func thumbnail(_ image: PendingImage) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
        return Image(uiImage: image.thumbnail)
            .resizable()
            .scaledToFill()
            .frame(width: 56, height: 56)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .overlay(alignment: .topTrailing) {
                Button {
                    GHaptics.light()
                    images.removeAll { $0.id == image.id }
                } label: {
                    GIcon(GSymbol.xmark, size: 8, weight: .bold)
                        .foregroundStyle(Theme.Color.text)
                        .frame(width: 20, height: 20)
                        .background(Theme.Color.shade.opacity(0.7), in: Circle())
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(GPressStyle())
                .offset(x: 8, y: -8)
                .accessibilityLabel("Remove image")
            }
            .padding(.top, 4)
            .padding(.trailing, 4)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Attached image")
    }
}
