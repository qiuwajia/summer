import SwiftUI
import MapKit

struct MapView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var location = LocationManager()
    @State private var isFollowingUser = true
    @State private var lastCenteredCoordinate: CLLocationCoordinate2D?
    @State private var position = MapCameraPosition.region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 31.1868, longitude: 121.4637),
            span: MKCoordinateSpan(latitudeDelta: 0.035, longitudeDelta: 0.035)
        )
    )
    @State private var selectedWalk: Walk?
    let onOpenWalk: (Walk) -> Void
    let onOpenPlace: (Place) -> Void

    private let walkPins: [(id: String, lat: Double, lon: Double)] = [
        ("w1", 31.1860, 121.4600),
        ("w2", 31.2120, 121.5500),
        ("w3", 31.2240, 121.4300),
    ]
    private let placePins: [(id: String, lat: Double, lon: Double)] = [
        ("p1", 31.1850, 121.4620),
        ("p2", 31.2300, 121.5600),
        ("p3", 31.2180, 121.4250),
        ("p4", 31.2750, 121.5200),
    ]

    var body: some View {
        ZStack {
            Map(position: $position) {
                UserAnnotation()

                ForEach(SeedData.places) { place in
                    if let pin = placePins.first(where: { $0.id == place.id }) {
                        Annotation(place.name, coordinate: CLLocationCoordinate2D(latitude: pin.lat, longitude: pin.lon)) {
                            Button(action: { onOpenPlace(place) }) {
                                ZStack {
                                    Circle().fill(Theme.green)
                                    Text(place.emoji).font(.system(size: 17))
                                }
                                .frame(width: 38, height: 38)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                            }
                        }
                    }
                }
                ForEach(app.data.walks) { walk in
                    if let pin = walkPins.first(where: { $0.id == walk.id }) {
                        Annotation(walk.dog, coordinate: CLLocationCoordinate2D(latitude: pin.lat, longitude: pin.lon)) {
                            Button(action: { selectedWalk = walk }) {
                                HStack(spacing: 6) {
                                    AvatarView(avatar: walk.dogAvatar, size: 30, corner: 15)
                                    Text(walk.dog).font(.system(size: 11, weight: .bold))
                                }
                                .padding(4).padding(.trailing, 10)
                                .background(.white).clipShape(Capsule())
                                .overlay(Capsule().stroke(Theme.orange, lineWidth: 2))
                            }
                        }
                    }
                }
            }
            .ignoresSafeArea()
            .simultaneousGesture(
                DragGesture(minimumDistance: 12).onChanged { _ in
                    // 用户手动拖动地图时暂停自动跟随，避免拖不动；点定位按钮可恢复
                    if isFollowingUser { isFollowingUser = false }
                }
            )

            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(Theme.muted)
                    Text("搜索这一带...").font(.system(size: 14)).foregroundColor(Theme.muted)
                    Spacer()
                    if location.isLocating {
                        Text("定位中...").font(.system(size: 11)).foregroundColor(Theme.orangeDeep)
                    }
                }
                .padding(.horizontal, 14).frame(height: 44).background(.white)
                .clipShape(RoundedRectangle(cornerRadius: 15)).padding(.horizontal, 16).padding(.top, 8)

                if let err = location.lastErrorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "location.slash.fill").font(.system(size: 12)).foregroundColor(Theme.coral)
                        Text(err).font(.system(size: 11.5)).foregroundColor(Theme.ink2).lineLimit(2)
                        Spacer()
                        Button(action: openSystemSettings) {
                            Text("去设置").font(.system(size: 11.5, weight: .bold)).foregroundColor(Theme.orangeDeep)
                        }
                    }
                    .padding(10)
                    .background(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 16).padding(.top, 6)
                }

                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Button(action: locateMeTapped) {
                            Image(systemName: isFollowingUser && location.currentLocation != nil ? "location.fill" : "location").font(.system(size: 19))
                                .foregroundColor(isFollowingUser && location.currentLocation != nil ? Theme.orangeDeep : Theme.ink)
                                .frame(width: 42, height: 42).background(.white).clipShape(RoundedRectangle(cornerRadius: 13))
                        }
                        .accessibilityIdentifier("map-locate-me-btn")
                    }.padding(.trailing, 16)
                }
                Button(action: { onOpenPlace(SeedData.places[0]) }) {
                    HStack {
                        Image(systemName: "plus")
                        Text("发起遛狗局").font(.system(size: 13, weight: .bold))
                    }
                    .foregroundColor(.white).padding(.horizontal, 20).padding(.vertical, 11)
                    .background(Theme.ink).clipShape(Capsule())
                }
                .padding(.top, 10)
                sheet
            }
        }
        .onAppear {
            app.track("viewMap")
            location.requestCurrentLocation()
        }
        .onDisappear { location.stopUpdating() }
        .onReceive(location.$currentLocation) { optionalLoc in
            guard let loc = optionalLoc, loc.horizontalAccuracy <= 200 else { return }
            // 默认自动跟随居中；小于约 10 米的原地 GPS 微抖动不移动镜头，保持画面稳定
            if isFollowingUser {
                let needsCenter: Bool
                if let last = lastCenteredCoordinate {
                    let d = CLLocation(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude)
                        .distance(from: CLLocation(latitude: last.latitude, longitude: last.longitude))
                    needsCenter = d > 10
                } else {
                    needsCenter = true
                }
                if needsCenter {
                    lastCenteredCoordinate = loc.coordinate
                    centerOnUser(loc.coordinate)
                }
            }
        }
        .sheet(item: $selectedWalk) { walk in
            WalkDetailSheet(walk: walk, onOpenChat: { onOpenWalk(walk) }).environmentObject(app)
        }
    }

    private func centerOnUser(_ coord: CLLocationCoordinate2D) {
        let delta = 0.012
        // 地图下方被「附近正在发生」卡片与搜索栏遮挡，将镜头中心略向南偏移，
        // 让蓝点落在上方开放可视区域的正中（约屏幕高度的 43% 处）而非几何全屏中心。
        let mapCameraCenter = CLLocationCoordinate2D(
            latitude: coord.latitude - delta * 0.07,
            longitude: coord.longitude
        )
        withAnimation {
            position = .region(MKCoordinateRegion(
                center: mapCameraCenter,
                span: MKCoordinateSpan(latitudeDelta: delta, longitudeDelta: delta)
            ))
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func locateMeTapped() {
        if location.authorizationStatus == .denied || location.authorizationStatus == .restricted {
            openSystemSettings()
            return
        }
        isFollowingUser = true
        if let coord = location.currentLocation?.coordinate {
            lastCenteredCoordinate = coord
            centerOnUser(coord)
            app.showToast("已开启位置自动居中")
        } else {
            location.requestCurrentLocation()
            app.showToast("正在获取你的实时位置…")
        }
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: 4).fill(Color(hex: "DDD8CE")).frame(width: 38, height: 4)
                .frame(maxWidth: .infinity)
            HStack {
                Text("附近正在发生").font(.system(size: 15, weight: .bold))
                Spacer()
                Text("实时更新 · \(app.data.walks.count) 场").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.orange)
            }.padding(.top, 10).padding(.bottom, 8)
            ForEach(app.data.walks.prefix(3)) { w in
                HStack(spacing: 11) {
                    AvatarView(avatar: w.dogAvatar, size: 44, corner: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                        Text("\(w.place) · \(w.time) · \(w.dist)").font(.system(size: 11)).foregroundColor(Theme.muted).lineLimit(1)
                    }
                    Spacer()
                    Button(action: { app.toggleJoin(w.id) }) {
                        Text(app.isJoined(w.id) ? "已加入" : "加入")
                            .font(.system(size: 11, weight: .bold)).foregroundColor(Theme.orangeDeep)
                            .padding(.horizontal, 12).padding(.vertical, 7).background(Theme.orangeSoft).clipShape(Capsule())
                    }
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .onTapGesture { selectedWalk = w }
            }
        }
        .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 16)
        .background(.white).clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
    }
}
