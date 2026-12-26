import SwiftUI

// MARK: - 真实搜索（活动 / 场所 / 狗友）

struct SearchSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var detailWalk: Walk?
    @State private var detailPlace: Place?
    @State private var postPlace: Place?

    private var matchedWalks: [Walk] {
        let publicPool = DiscoveryLogic.visibleWalks(app.data.walks, hostedMine: app.data.hostedMine, filter: .standard, area: "全部区域")
        return DiscoveryLogic.searchWalks(publicPool, query: query)
    }
    private var matchedPlaces: [Place] { DiscoveryLogic.searchPlaces(SeedData.places, query: query) }
    private var matchedFriends: [Friend] { DiscoveryLogic.searchFriends(SeedData.friends, query: query) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(Theme.muted)
                    TextField("搜索遛狗点、狗友、品种或活动", text: $query).accessibilityIdentifier("search-input")
                        .textInputAutocapitalization(.never)
                    if !query.isEmpty {
                        Button(action: { query = "" }) { Image(systemName: "xmark.circle.fill").foregroundColor(Theme.muted) }
                    }
                }
                .padding(12).background(.white).clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
                .padding(16)

                if !query.trimmingCharacters(in: .whitespaces).isEmpty &&
                    matchedWalks.isEmpty && matchedPlaces.isEmpty && matchedFriends.isEmpty {
                    ContentUnavailableView("没有找到相关内容", systemImage: "magnifyingglass",
                        description: Text("试试搜索「滨江」「柯基」「草坪」等关键词"))
                    Spacer()
                } else {
                    List {
                        if !matchedWalks.isEmpty {
                            Section("遛狗局 (\(matchedWalks.count))") {
                                ForEach(matchedWalks.prefix(10)) { walk in
                                    Button(action: { detailWalk = walk }) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(walk.title).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                                            Text("\(walk.place) · \(walk.time) · \(app.displayDistance(walk.dist))").font(.system(size: 11)).foregroundColor(Theme.muted)
                                        }
                                    }
                                }
                            }
                        }
                        if !matchedPlaces.isEmpty {
                            Section("遛狗场所 (\(matchedPlaces.count))") {
                                ForEach(matchedPlaces) { place in
                                    Button(action: { detailPlace = place }) {
                                        HStack {
                                            Text(place.emoji)
                                            VStack(alignment: .leading) {
                                                Text(place.name).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                                                Text(place.addr).font(.system(size: 11)).foregroundColor(Theme.muted)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if !matchedFriends.isEmpty {
                            Section("附近狗友 (\(matchedFriends.count))") {
                                ForEach(matchedFriends) { friend in
                                    HStack {
                                        GradientAvatar(emoji: friend.emoji, colors: friend.color, size: 36)
                                        VStack(alignment: .leading) {
                                            Text("\(friend.name) · \(friend.breed)").font(.system(size: 13.5, weight: .semibold)).foregroundColor(Theme.ink)
                                            Text("距离 \(app.displayDistance(friend.dist))").font(.system(size: 11)).foregroundColor(Theme.muted)
                                        }
                                        Spacer()
                                        Button(app.data.quest.greeted[friend.id] == true ? "已打招呼" : "打招呼") {
                                            app.greetFriend(friend.id)
                                        }
                                        .font(.system(size: 12, weight: .bold)).foregroundColor(Theme.orangeDeep)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .background(Theme.bg)
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .sheet(item: $detailWalk) { walk in
                WalkDetailSheet(walk: walk, onOpenChat: { detailWalk = nil }).environmentObject(app)
            }
            .sheet(item: $detailPlace) { place in
                PlaceDetailSheet(place: place, onCreateWalk: { p in
                    detailPlace = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { postPlace = p }
                }).environmentObject(app)
            }
            .sheet(item: $postPlace) { place in
                PostView(initialPlace: place).environmentObject(app)
            }
        }
    }
}

// MARK: - 真实筛选（距离 / 时间 / 犬型）

struct FilterSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var draft = WalkFilter.standard

    var body: some View {
        NavigationStack {
            Form {
                Section("最大距离") {
                    VStack(alignment: .leading) {
                        Text(draft.maxDistanceKm >= 10 ? "不限距离" : "\(Int(draft.maxDistanceKm)) km 以内")
                            .font(.system(size: 15, weight: .bold)).foregroundColor(Theme.orangeDeep)
                        Slider(value: $draft.maxDistanceKm, in: 1...10, step: 1)
                    }
                }
                Section("活动时间") {
                    Picker("活动时间", selection: $draft.timeFilter) {
                        Text("全部").tag("all")
                        Text("今天").tag("today")
                        Text("周末").tag("weekend")
                    }
                    .pickerStyle(.segmented)
                }
                Section("犬型标签") {
                    Picker("犬型标签", selection: $draft.sizeFilter) {
                        Text("不限").tag("all")
                        Text("大型犬友好").tag("large")
                        Text("中小型犬").tag("smallMedium")
                    }
                    .pickerStyle(.menu)
                }
            }
            .navigationTitle("筛选遛狗局")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("重置") { draft = .standard } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("应用筛选") {
                        app.data.walkFilter = draft
                        app.persist()
                        dismiss()
                    }.bold().foregroundColor(Theme.orangeDeep)
                }
            }
            .onAppear { draft = app.data.walkFilter }
        }
    }
}

// MARK: - 区域选择

struct AreaPickerSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(DiscoveryLogic.areas, id: \.self) { area in
                Button(action: {
                    app.data.selectedArea = area
                    app.persist()
                    dismiss()
                }) {
                    HStack {
                        Text(area).foregroundColor(Theme.ink)
                        Spacer()
                        if app.data.selectedArea == area {
                            Image(systemName: "checkmark").foregroundColor(Theme.orange)
                        }
                    }
                }
            }
            .navigationTitle("切换关注区域")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
