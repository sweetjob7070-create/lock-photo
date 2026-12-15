import PhotosUI
import SwiftUI
import WidgetKit

struct ContentView: View {
    @State private var selectedItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var statusMessage = ""

    private let cream = Color(red: 253 / 255, green: 248 / 255, blue: 244 / 255) // #FDF8F4
    private let pink = Color(red: 227 / 255, green: 109 / 255, blue: 133 / 255) // #E36D85

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    previewSection
                    chooseSection
                    lockCardSection

                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .background(cream.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(cream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .onAppear {
                image = SharedStore.loadImage()
            }
            .onChange(of: selectedItem) { _, newItem in
                Task { await loadPickedImage(newItem) }
            }
        }
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("要顯示的圖片", systemImage: "photo")
                .font(.headline)
                .foregroundStyle(.primary)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("尚未選擇圖片")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .padding()
        .background(cream)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(pink, lineWidth: 1.5)
        }
    }

    private var chooseSection: some View {
        PhotosPicker(selection: $selectedItem, matching: .images) {
            Label("從照片選擇圖片", systemImage: "photo.badge.plus")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(pink)
                .clipShape(Capsule())
                .shadow(color: pink.opacity(0.45), radius: 12, x: 0, y: 8)
        }
    }

    private var lockCardSection: some View {
        Button {
            Task { await startLockScreenOnlyCard() }
        } label: {
            Label("圖片顯示4小時", systemImage: "lock.rectangle.stack")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(pink)
                .clipShape(Capsule())
                .shadow(color: pink.opacity(0.45), radius: 12, x: 0, y: 8)
        }
        .disabled(image == nil)
        .opacity(image == nil ? 0.5 : 1)
    }

    private func loadPickedImage(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            if let data = try await item.loadTransferable(type: Data.self),
               let picked = UIImage(data: data) {
                await MainActor.run {
                    apply(image: picked)
                }
            }
        } catch {
            await MainActor.run {
                statusMessage = "讀取圖片失敗：\(error.localizedDescription)"
            }
        }
    }

    private func apply(image newImage: UIImage) {
        image = newImage
        let shared = SharedStore.save(newImage)
        WidgetCenter.shared.reloadAllTimelines()
        statusMessage = shared
            ? "圖片已儲存，鎖定卡會使用這張圖。"
            : "圖片已儲存在 App 內，但共用空間無法寫入，鎖定卡可能讀不到。請把錯誤訊息截圖給奶茶看。"
    }

    private func startLockScreenOnlyCard() async {
        do {
            try await LockCardService.startLockScreenOnlyCard()
            statusMessage = "已設定"
        } catch {
            statusMessage = "設定失敗：\(error.localizedDescription)"
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
