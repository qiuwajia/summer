import SwiftUI

enum ProfileSheet: Identifiable {
    case footprints, addDog, hostedWalks, joinedWalks, privacy, notifications, settings

    var id: String {
        switch self {
        case .footprints: return "footprints"
        case .addDog: return "addDog"
        case .hostedWalks: return "hosted"
        case .joinedWalks: return "joined"
        case .privacy: return "privacy"
        case .notifications: return "notifications"
        case .settings: return "settings"
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var footprints: FootprintStore
    @State private var activeSheet: ProfileSheet? = nil
    let onOpenQuest: () -> Void

    private var level: (current: Level, next: Level?) {
        QuestEngine.currentLevel(xp: app.data.quest.xp)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    LinearGradient(colors: [Theme.coral, Theme.orangeDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
                    HStack(spacing: 14) {
                        Image("dog-golden").resizable().scaledToFill()
                            .frame(width: 62, height: 62).clipShape(Circle())
                            .overlay(Circle().stroke(.white.opacity(0.7), lineWidth: 3))
                        VStack(alignment: .leading) {
                            Text("狗爸狗妈档案").font(.system(size: 19, weight: .heavy)).foregroundColor(.white)
                            Text("📍 上海 · \(app.data.selectedArea == "全部区域" ? "徐汇滨江" : app.data.selectedArea)").font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
                            HStack(spacing: 22) {
                                stat("\(app.myDogs.count)", "我的狗狗")
                                stat("\(app.data.joinedMine.count)", "参与活动")
                                stat("\(SeedData.friends.count)", "狗友")
                            }.padding(.top, 8)
                        }
                    }.padding(18)
                    Text("🐾").font(.system(size: 100)).opacity(0.12).offset(x: 240, y: 30)
                }
                .frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 22))
                .padding(.horizontal, 20).padding(.top, 2)

                Button(action: onOpenQuest) {
                    HStack(spacing: 12) {
                        ZStack {
                            LinearGradient(colors: [Theme.coral, Theme.orangeDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
                            Text(level.current.icon).font(.system(size: 24))
                        }.frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 13))
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("Lv.\(level.current.lv) \(level.current.name)").font(.system(size: 13, weight: .bold))
                                Spacer()
                                Text("任务中心 ›").font(.system(size: 10.5, weight: .semibold)).foregroundColor(Theme.orange)
                            }
                            ProgressBar(fraction: level.next.map { Double(app.data.quest.xp) / Double($0.min) } ?? 1, height: 5)
                            Text("\(app.data.quest.xp) 经验" + (level.next.map { " · 距升级还差 \($0.min - app.data.quest.xp)" } ?? " · 已满级"))
                                .font(.system(size: 9.5)).foregroundColor(Theme.muted)
                        }
                    }
                    .padding(13).background(.white).clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
                }
                .padding(.horizontal, 20).padding(.top, 16)

                SectionTitle(title: "🐕 我的毛孩子", action: "+ 添加 / 管理", onTap: { activeSheet = .addDog })
                    .accessibilityIdentifier("profile-add-dog-section")
                    .padding(.top, 20)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(app.myDogs) { dog in
                        Button(action: { activeSheet = .addDog }) {
                            HStack(spacing: 10) {
                                AvatarView(avatar: dog.avatar, size: 44, corner: 12)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(dog.name).font(.system(size: 13, weight: .bold)).lineLimit(1)
                                    Text("\(dog.breed) · \(dog.age)").font(.system(size: 10)).foregroundColor(Theme.muted).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(11).background(.white).clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 4)

                VStack(spacing: 0) {
                    menu("🎯", "任务与徽章", "\(app.data.quest.badges.count) 枚徽章", onOpenQuest)
                    menu("📢", "我发起的活动", "\(app.hostedWalks.count) 场", { activeSheet = .hostedWalks })
                    menu("🐾", "我报名的活动", "\(app.data.joinedMine.count) 场", { activeSheet = .joinedWalks })
                    menu("🗺️", "我和狗狗 · 足迹", footprints.summaryText, { activeSheet = .footprints })
                        .accessibilityIdentifier("profile-menu-footprints")
                    menu("🏅", "成就徽章", "\(app.data.quest.badges.count)/\(QuestDefs.badges.count)", onOpenQuest)
                }
                .background(.white).clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line, lineWidth: 1))
                .padding(.horizontal, 20).padding(.top, 20)

                VStack(spacing: 0) {
                    menu("🔒", "隐私与安全", app.data.privacy.blurDistance ? "距离已模糊" : "标准距离", { activeSheet = .privacy })
                    menu("🔔", "消息通知", "权限与提醒", { activeSheet = .notifications })
                    menu("⚙️", "设置", "v0.3.0", { activeSheet = .settings })
                }
                .background(.white).clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line, lineWidth: 1))
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 20)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheet(item: $activeSheet) { item in
            switch item {
            case .footprints:
                FootprintsView().environmentObject(app).environmentObject(footprints)
            case .addDog:
                AddDogSheet().environmentObject(app)
            case .hostedWalks:
                MyWalksSheet(mode: .hosted).environmentObject(app)
            case .joinedWalks:
                MyWalksSheet(mode: .joined).environmentObject(app)
            case .privacy:
                PrivacySettingsSheet().environmentObject(app)
            case .notifications:
                NotificationSettingsSheet().environmentObject(app)
            case .settings:
                GeneralSettingsSheet().environmentObject(app).environmentObject(footprints)
            }
        }
        .onChange(of: app.openFootprintsRequested) { _, requested in
            if requested {
                app.openFootprintsRequested = false
                activeSheet = .footprints
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack { Text(value).font(.system(size: 16, weight: .heavy)).foregroundColor(.white); Text(label).font(.system(size: 10)).foregroundColor(.white.opacity(0.85)) }
    }

    private func menu(_ icon: String, _ title: String, _ value: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack { Theme.orangeSoft; Text(icon).font(.system(size: 17)) }
                    .frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 10))
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                Spacer()
                Text(value).font(.system(size: 12)).foregroundColor(Theme.muted)
                Text("›").foregroundColor(Theme.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        }
        .overlay(Rectangle().frame(height: 1).foregroundColor(Theme.line), alignment: .bottom)
    }
}
