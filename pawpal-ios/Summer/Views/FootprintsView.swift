import SwiftUI
import PhotosUI
import MapKit
import CoreLocation

struct FootprintsView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: FootprintStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var importDogId = "d1"
    @State private var defaultVisibility: FootprintVisibility = .privateOnly
    @State private var filterDog = "all"
    @State private var filterVisibility: FootprintVisibility? = nil
    @State private var isImporting = false
    @State private var selectedId: String? = nil
    @State private var cameraPosition = MapCameraPosition.region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 31.215, longitude: 121.49),
            span: MKCoordinateSpan(latitudeDelta: 0.16, longitudeDelta: 0.16)
        )
    )
    @State private var showManual = false
    @State private var renameTarget: Footprint? = nil
    @State private var renameText = ""
    @State private var banner: String? = nil

    private var filteredItems: [Footprint] {
        store.filtered(dogId: filterDog == "all" ? nil : filterDog, visibility: filterVisibility)
    }

    private var chronological: [Footprint] {
        filteredItems.sorted { $0.capturedAt < $1.capturedAt }
    }

    private var stats: FootprintStats {
        FootprintStore.stats(for: filteredItems)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        hero
                        importControls
                        Text("💡 微信保存图、截图或丢失原始元数据的 HEIC 图通常没有 EXIF 位置，可用手动补点。原图与 EXIF 仅在本地读取，不会上传；公开足迹统一模糊到约 1km。")
                            .font(.system(size: 11))
                            .foregroundColor(Theme.muted)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)

                        footprintMap

                        filterBar

                        if filteredItems.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredItems) { item in
                                    card(item)
                                        .id(item.id)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: selectedId) { _, newId in
                    if let newId {
                        withAnimation { proxy.scrollTo(newId, anchor: .center) }
                    }
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("我和狗狗 · 足迹")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("+ 补点") { showManual = true }
                }
            }
            .overlay(alignment: .top) {
                if let banner {
                    Text(banner)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Theme.ink.opacity(0.92)).clipShape(Capsule())
                        .padding(.top, 48)
                        .transition(.opacity)
                        .zIndex(10)
                }
            }
        }
        .sheet(isPresented: $showManual) {
            ManualFootprintSheet(defaultDogId: importDogId, defaultVisibility: defaultVisibility)
                .environmentObject(app)
                .environmentObject(store)
        }
        .alert("给足迹起个名字", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("例如：徐汇滨江落日", text: $renameText)
            Button("保存") {
                if let target = renameTarget { store.rename(id: target.id, newName: renameText) }
                renameTarget = nil
            }
            Button("取消", role: .cancel) { renameTarget = nil }
        }
        .onChange(of: selectedPhotos) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task { await importPhotos(newItems) }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("WALK WITH DOGS")
                .font(.system(size: 10, weight: .heavy))
                .foregroundColor(.white.opacity(0.85))
            Text("把每一次撒欢，钉在地图上")
                .font(.system(size: 21, weight: .heavy))
                .foregroundColor(.white)
            Text("读取照片拍摄位置与时间，和豆包、麻糬一起回顾去过的草坪与街角。")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.9))

            HStack(spacing: 0) {
                statCell("\(stats.count)", "照片足迹")
                statCell("\(stats.placeGrids)", "地点网格")
                statCell(String(format: "%.1f", stats.routeKm), "连线里程 km")
            }
            .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Theme.coral, Theme.orangeDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 22))
    }

    private func statCell(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 20, weight: .heavy)).foregroundColor(.white)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundColor(.white.opacity(0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
    }

    private var importControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 20, matching: .images) {
                    HStack {
                        Image(systemName: "photo.badge.plus")
                        Text(isImporting ? "正在读取位置…" : "从照片生成足迹")
                    }
                    .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(isImporting ? Theme.muted : Theme.orange).clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(isImporting)

                Button(action: { showManual = true }) {
                    Text("📍 手动补点").font(.system(size: 13, weight: .bold))
                        .frame(width: 112).padding(.vertical, 12)
                        .background(Theme.orangeSoft).foregroundColor(Theme.orangeDeep)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityIdentifier("footprints-manual-open")
            }

            VStack(spacing: 8) {
                HStack {
                    Text("本次关联狗狗").font(.system(size: 12.5)).foregroundColor(Theme.ink2)
                    Spacer()
                    Picker("本次关联狗狗", selection: $importDogId) {
                        ForEach(app.myDogs) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden().pickerStyle(.menu)
                    .font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                }
                Divider().background(Theme.line)
                HStack {
                    Text("默认可见范围").font(.system(size: 12.5)).foregroundColor(Theme.ink2)
                    Spacer()
                    Picker("默认可见范围", selection: $defaultVisibility) {
                        ForEach(FootprintVisibility.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.menu)
                    .font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                }
            }
            .padding(12).background(.white).clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private var footprintMap: some View {
        Map(position: $cameraPosition) {
            if chronological.count > 1 {
                MapPolyline(coordinates: chronological.map { $0.displayCoordinate })
                    .stroke(Theme.orange, lineWidth: 3)
            }
            ForEach(Array(chronological.enumerated()), id: \.element.id) { index, item in
                Annotation(item.placeName, coordinate: item.displayCoordinate) {
                    Button(action: { selectedId = item.id }) {
                        ZStack(alignment: .topTrailing) {
                            thumbnailView(item, size: 42, corner: 21)
                                .overlay(Circle().stroke(selectedId == item.id ? Theme.ink : .white, lineWidth: selectedId == item.id ? 3 : 2))
                            Text("\(index + 1)")
                                .font(.system(size: 9, weight: .heavy)).foregroundColor(.white)
                                .frame(width: 17, height: 17).background(Theme.orangeDeep).clipShape(Circle())
                                .offset(x: 5, y: -5)
                        }
                    }
                }
            }
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: .topLeading) {
            Text("🐾 足迹轨迹 · \(chronological.count) 站")
                .font(.system(size: 11, weight: .bold)).foregroundColor(Theme.ink)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.white.opacity(0.92)).clipShape(Capsule())
                .padding(10)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    filterChip(nil, "全部")
                    filterChip(.privateOnly, "仅自己")
                    filterChip(.friends, "好友")
                    filterChip(.publicBlur, "公开模糊")
                }
            }
            Picker("狗狗筛选", selection: $filterDog) {
                Text("全部狗狗").tag("all")
                ForEach(app.myDogs) { Text($0.name).tag($0.id) }
            }
            .font(.system(size: 11, weight: .semibold))
            .pickerStyle(.menu)
        }
    }

    private func filterChip(_ value: FootprintVisibility?, _ title: String) -> some View {
        let active = filterVisibility == value
        return Button(action: { filterVisibility = value }) {
            Text(title).font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(active ? Theme.ink : Color.white)
                .foregroundColor(active ? .white : Theme.ink2)
                .clipShape(Capsule())
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text("🐕").font(.system(size: 44))
            Text(store.items.isEmpty ? "还没有你们的足迹" : "当前筛选下还没有足迹")
                .font(.system(size: 15, weight: .bold))
            Text(store.items.isEmpty ? "选几张带定位的遛狗照片，或先载入示例看看效果。" : "试试切换上方的筛选条件。")
                .font(.system(size: 12)).foregroundColor(Theme.muted).multilineTextAlignment(.center)
            if store.items.isEmpty {
                Button("✨ 载入示例足迹") {
                    store.loadSamples()
                    updateMapRegion()
                    showBanner("已载入 3 条示例足迹")
                }
                .font(.system(size: 12.5, weight: .bold)).foregroundColor(Theme.orangeDeep)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Theme.orangeSoft).clipShape(Capsule())
                .accessibilityIdentifier("footprints-load-samples")
            }
        }
        .padding(28).frame(maxWidth: .infinity).background(.white).clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private func card(_ item: Footprint) -> some View {
        let dog = app.myDogs.first(where: { $0.id == item.dogId }) ?? app.myDogs[0]
        let coord = item.displayCoordinate
        return HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                thumbnailView(item, size: 76, corner: 13)
                Text(item.source.label).font(.system(size: 8.5, weight: .heavy)).foregroundColor(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Theme.ink.opacity(0.75)).clipShape(Capsule())
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.placeName).font(.system(size: 13.5, weight: .bold)).foregroundColor(Theme.ink).lineLimit(2)
                Text("\(formattedDate(item.capturedAt)) · 和 \(dog.name)")
                    .font(.system(size: 11)).foregroundColor(Theme.muted)
                Text("📍 \(String(format: "%.2f, %.2f", coord.latitude, coord.longitude)) · \(item.visibility.label)")
                    .font(.system(size: 10.5)).foregroundColor(Theme.ink2)

                HStack(spacing: 8) {
                    Button("高德") { openAmap(item) }
                    Button("改名") {
                        renameText = item.placeName
                        renameTarget = item
                    }
                    Menu("范围") {
                        ForEach(FootprintVisibility.allCases) { vis in
                            Button(vis.label) { store.updateVisibility(id: item.id, visibility: vis) }
                        }
                    }
                    Spacer()
                    Button("删除", role: .destructive) { store.delete(id: item.id) }
                }
                .font(.system(size: 11, weight: .semibold))
                .padding(.top, 4)
            }
        }
        .padding(12)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(selectedId == item.id ? Theme.orange : Theme.line, lineWidth: selectedId == item.id ? 2 : 1))
        .onTapGesture { selectedId = item.id }
    }

    @ViewBuilder
    private func thumbnailView(_ item: Footprint, size: CGFloat, corner: CGFloat) -> some View {
        if let data = item.thumbnailData, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage).resizable().scaledToFill()
                .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: corner))
        } else {
            let dog = app.myDogs.first(where: { $0.id == item.dogId }) ?? app.myDogs[0]
            AvatarView(avatar: dog.avatar, size: size, corner: corner)
        }
    }

    private func formattedDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy.MM.dd HH:mm"
        return f.string(from: date)
    }

    private func showBanner(_ text: String) {
        withAnimation { banner = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            await MainActor.run { withAnimation { banner = nil } }
        }
    }

    @MainActor
    private func updateMapRegion() {
        let coords = filteredItems.map { $0.displayCoordinate }
        guard !coords.isEmpty else { return }
        let lats = coords.map { $0.latitude }, lons = coords.map { $0.longitude }
        let minLat = lats.min()!, maxLat = lats.max()!
        let minLon = lons.min()!, maxLon = lons.max()!
        let latDelta = max(0.03, (maxLat - minLat) * 1.4)
        let lonDelta = max(0.03, (maxLon - minLon) * 1.4)
        withAnimation {
            cameraPosition = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            ))
        }
    }

    private func openAmap(_ item: Footprint) {
        let coord = item.displayCoordinate
        let name = item.placeName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://uri.amap.com/marker?position=\(coord.longitude),\(coord.latitude)&name=\(name)&src=summer&callnative=0") {
            openURL(url)
        }
    }

    @MainActor
    private func importPhotos(_ photoItems: [PhotosPickerItem]) async {
        isImporting = true
        defer {
            isImporting = false
            selectedPhotos = []
        }
        var added = 0, missing = 0
        for photo in photoItems.prefix(20) {
            guard let data = try? await photo.loadTransferable(type: Data.self) else {
                missing += 1
                continue
            }
            let meta = EXIFReader.read(from: data)
            guard EXIFReader.isValidCoordinate(latitude: meta.latitude, longitude: meta.longitude),
                  let lat = meta.latitude, let lon = meta.longitude else {
                missing += 1
                continue
            }
            let name = await reversePlaceName(latitude: lat, longitude: lon)
            let thumb = Self.makeThumbnailData(from: data)
            store.add(Footprint(
                id: UUID().uuidString,
                dogId: importDogId,
                placeName: name,
                latitude: lat,
                longitude: lon,
                capturedAt: meta.timestamp ?? Date(),
                visibility: defaultVisibility,
                source: .exif,
                thumbnailData: thumb
            ))
            added += 1
        }
        updateMapRegion()
        showBanner("已生成 \(added) 个足迹" + (missing > 0 ? "；\(missing) 张无 EXIF 位置，可手动补点" : " 🐾"))
    }

    private func reversePlaceName(latitude: Double, longitude: Double) async -> String {
        let fallback = String(format: "拍摄地 · %.3f, %.3f", latitude, longitude)
        guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(
            CLLocation(latitude: latitude, longitude: longitude)
        ).first else { return fallback }
        let parts = [placemark.subLocality, placemark.name].compactMap { $0 }.filter { !$0.isEmpty }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        return placemark.locality ?? fallback
    }

    /// 重绘为最大 360px 的 JPEG 缩略图，新图不携带原始 EXIF。
    static func makeThumbnailData(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 360
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, round(image.size.width * scale)), height: max(1, round(image.size.height * scale)))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.72) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

private struct ManualFootprintSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: FootprintStore
    @State private var presetIndex = 0
    @State private var placeName: String
    @State private var latText: String
    @State private var lonText: String
    @State private var capturedAt = Date()
    @State private var dogId: String
    @State private var visibility: FootprintVisibility
    @State private var errorText: String? = nil

    init(defaultDogId: String, defaultVisibility: FootprintVisibility) {
        let preset = FootprintStore.presets[0]
        _presetIndex = State(initialValue: 0)
        _placeName = State(initialValue: preset.name)
        _latText = State(initialValue: String(format: "%.4f", preset.latitude))
        _lonText = State(initialValue: String(format: "%.4f", preset.longitude))
        _dogId = State(initialValue: defaultDogId)
        _visibility = State(initialValue: defaultVisibility)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("常用遛狗地点") {
                    Picker("地点预设", selection: $presetIndex) {
                        ForEach(FootprintStore.presets) { Text($0.name).tag($0.id) }
                    }
                    .onChange(of: presetIndex) { _, idx in
                        let p = FootprintStore.presets.first(where: { $0.id == idx }) ?? FootprintStore.presets[0]
                        placeName = p.name
                        latText = String(format: "%.4f", p.latitude)
                        lonText = String(format: "%.4f", p.longitude)
                    }
                    TextField("地点名称", text: $placeName).accessibilityIdentifier("manual-name-field")
                }
                Section("位置坐标") {
                    TextField("纬度 (-90~90)", text: $latText).keyboardType(.numbersAndPunctuation)
                    TextField("经度 (-180~180)", text: $lonText).keyboardType(.numbersAndPunctuation)
                    DatePicker("拍摄日期", selection: $capturedAt)
                }
                Section("归属与隐私") {
                    Picker("关联狗狗", selection: $dogId) {
                        ForEach(app.myDogs) { Text($0.name).tag($0.id) }
                    }
                    Picker("可见范围", selection: $visibility) {
                        ForEach(FootprintVisibility.allCases) { Text($0.label).tag($0) }
                    }
                }
                if let errorText {
                    Text(errorText).font(.system(size: 12)).foregroundColor(.red)
                }
            }
            .navigationTitle("手动添加足迹")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }.bold()
                }
            }
        }
    }

    private func save() {
        guard !placeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let lat = Double(latText), let lon = Double(lonText),
              EXIFReader.isValidCoordinate(latitude: lat, longitude: lon) else {
            errorText = "请填写有效的地点名称、经纬度（且不能为 0,0）。"
            return
        }
        store.add(Footprint(
            id: UUID().uuidString,
            dogId: dogId,
            placeName: placeName.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: lat,
            longitude: lon,
            capturedAt: capturedAt,
            visibility: visibility,
            source: .manual,
            thumbnailData: nil
        ))
        dismiss()
    }
}
