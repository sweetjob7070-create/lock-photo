import PhotosUI
import SwiftUI
import WidgetKit

struct ContentView: View {
    @State private var selectedItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var statusMessage = ""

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
            .navigationTitle("諾亞方舟")
            .onAppear {
                image = SharedStore.loadImage()
            }
            .onChange(of: selectedItem) { _, newItem in
                Task { await loadPickedImage(newItem) }
            }
        }
    }

    private var previewSection: some View {
        GroupBox {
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
        } label: {
            Label("要顯示的圖片", systemImage: "photo")
        }
    }

    private var chooseSection: some View {
        PhotosPicker(selection: $selectedItem, matching: .images) {
            Label("從照片選擇圖片", systemImage: "photo.badge.plus")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
    }

    private var lockCardSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                Task { await startLockScreenOnlyCard() }
            } label: {
                Label("圖片顯示4小時", systemImage: "lock.rectangle.stack")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(image == nil)

        }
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
            statusMessage = "已設定：動態島不會留著，鎖定畫面大卡最多保留 4 小時。"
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

// Simplified UI: lock card only.
// build retry
// morning retry
// retry build
// retry now

// queue 1797275075

// queue extra 1 1797275138285639126

// queue extra 2 1797275150045867452

// queue extra 3 1797275162445289810

// queue extra 4 1797275174151501730

// queue extra 5 1797275186637985264

// matrix queue 1 1797275402098422511

// matrix queue 2 1797275415165507880

// matrix queue 3 1797275427414783248

// noah ark queue 1797278610

// noah ark icon queue 1797278710

// noah queue extra 1 1797278754529199150

// noah queue extra 2 1797278768478058753

// noah queue extra 3 1797278781661418338
