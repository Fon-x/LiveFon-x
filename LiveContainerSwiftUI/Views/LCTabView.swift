//
//  TabView.swift
//  LiveContainerSwiftUI
//
//  Created by s s on 2024/8/21.
//

import Foundation
import SwiftUI
import PhotosUI
import AVKit

struct LCTabView: View {
    @State private var showHiddenAppsPage = false
    @State var errorShow = false
    @State var crashReportShow = false
    @State var errorInfo = ""
    
    @EnvironmentObject var sharedModel : SharedModel
    @EnvironmentObject var sceneDelegate: SceneDelegate
    @State var shouldToggleMainWindowOpen = false
    @Environment(\.scenePhase) var scenePhase
    @StateObject var downloadHelper = DownloadHelper()
    @StateObject private var addOnControllers = LCTabControllerStore()

    let pub = NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)
    
    var body: some View {
        TabView(selection: $sharedModel.selectedTab) {
            ForEach(sharedModel.visibleTabs) { tab in
                tabContent(tab)
                    .tabItem {
                        Label(tab.title, systemImage: tab.systemImage)
                    }
                    .badge(sharedModel.tabBadges[tab.id].map { Text(verbatim: $0) })
                    .tag(tab.id)
            }
            FonStudioHubView(
            )
    .tabItem {
        Label("Студия", systemImage: "sparkles.rectangle.stack")
    }
    .tag("fon_studio")

        }
        .downloadAlert(helper: downloadHelper)
        .environmentObject(downloadHelper)
        .alert("lc.common.error".loc, isPresented: $errorShow){
            Button("lc.common.ok".loc, action: {
            })
            Button("lc.common.copy".loc, action: {
                copyError()
            })
        } message: {
            Text(errorInfo)
        }
        .sheet(isPresented: $showHiddenAppsPage) {
            LCAppListView()
                .downloadAlert(helper: downloadHelper)
                .environmentObject(downloadHelper)
        }
        .sheet(isPresented: $crashReportShow) {
            NavigationView {
                ScrollView {
                    Text(errorInfo)
                        .font(.system(size: 12).monospaced())
                        .fixedSize(horizontal: false, vertical: false)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if #available(iOS 16.0, *) {
                            if let log = UserDefaults.lcShared().url(forKey: "LC32BitTranslationLayerLogFile") {
                                ShareLink(item: log)
                            } else {
                                ShareLink(item: errorInfo)
                            }
                        } else {
                            Button("lc.common.copy".loc) {
                                copyError()
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("lc.common.ok".loc, action: {
                            crashReportShow = false
                        })
                    }
                }
                .navigationTitle("lc.common.error".loc)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task {
            closeDuplicatedWindow()
            checkLastLaunchError()
            checkTeamId()
            checkAndSaveBundleId()
            checkGetTaskAllow()
            checkPrivateContainerBookmark()
        }
        .onReceive(pub) { out in
            if let scene1 = sceneDelegate.window?.windowScene, let scene2 = out.object as? UIWindowScene, scene1 == scene2 {
                if shouldToggleMainWindowOpen {
                    DataManager.shared.model.mainWindowOpened = false
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.InstallAppNotification)) { notification in
            if let info = notification.object as? [String: Any], let url = info["url"] as? URL {
                openAppsPage(.install(url))
            }
        }
        .onOpenURL { url in
            dispatchURL(url: url)
        }
    }
    
    @ViewBuilder
    private func tabContent(_ tab: LCTab) -> some View {
        switch tab.id {
        case "apps":
            LCAppListView()
                .ignoresSafeArea(.container)
        case "tweaks":
            LCTweaksView()
        case "settings":
            LCSettingsView()
        default:
            if let item = tab.addOnItem {
                LCTabBarItemView(item: item, controllers: addOnControllers)
                    .ignoresSafeArea(.container)
            }
        }
    }

    func dispatchURL(url: URL) {
        if url.isFileURL || url.scheme?.lowercased() == "sidestore" {
            openAppsPage(.open(url))
            return
        }
        switch url.host?.lowercased() {
        case "livecontainer-launch", "install", "open-web-page", "open-url":
            openAppsPage(.open(url))
        case "certificate":
            sharedModel.selectedTab = "settings"
            sharedModel.settingsDeepLink = url
        default:
            LCUITweakHelper.handle(url)
        }
    }

    private func openAppsPage(_ request: SharedModel.AppRequest) {
        sharedModel.appRequest = request
        if sharedModel.tabLayout.isVisible("apps") {
            sharedModel.selectedTab = "apps"
        } else {
            showHiddenAppsPage = true
        }
    }

    func closeDuplicatedWindow() {
        if let session = sceneDelegate.window?.windowScene?.session, DataManager.shared.model.mainWindowOpened {
            UIApplication.shared.requestSceneSessionDestruction(session, options: nil) { e in
                print(e)
            }
        } else {
            shouldToggleMainWindowOpen = true
        }
        DataManager.shared.model.mainWindowOpened = true
    }
    
    func checkLastLaunchError() {
        var errorStr = UserDefaults.standard.string(forKey: "error")
        
        if errorStr == nil && UserDefaults.standard.bool(forKey: "SigningInProgress") {
            errorStr = "lc.signer.crashDuringSignErr".loc
            UserDefaults.standard.removeObject(forKey: "SigningInProgress")
        }
        
        guard let errorStr else {
            return
        }
        UserDefaults.standard.removeObject(forKey: "error")
        errorInfo = errorStr
        crashReportShow = true
    }
    
    func copyError() {
        UIPasteboard.general.string = errorInfo
    }
    
    func checkTeamId() {
        if let certificateTeamId = UserDefaults.standard.string(forKey: "LCCertificateTeamId") {
            if DataManager.shared.model.multiLCStatus != 2 {
                return
            }
            
            guard let primaryLCTeamId = Bundle.main.infoDictionary?["PrimaryLiveContainerTeamId"] as? String else {
                print("Unable to find PrimaryLiveContainerTeamId")
                return
            }
            if certificateTeamId != primaryLCTeamId {
                errorInfo = "lc.settings.multiLC.teamIdMismatch".loc
                errorShow = true
                return
            }
            return
        }
        
        guard let currentTeamId = LCSharedUtils.teamIdentifier() else {
            print("Failed to determine team id.")
            return
        }
        
        if DataManager.shared.model.multiLCStatus == 2 {
            guard let primaryLCTeamId = Bundle.main.infoDictionary?["PrimaryLiveContainerTeamId"] as? String else {
                print("Unable to find PrimaryLiveContainerTeamId")
                return
            }
            if currentTeamId != primaryLCTeamId {
                errorInfo = "lc.settings.multiLC.teamIdMismatch".loc
                errorShow = true
                return
            }
        }
        UserDefaults.standard.set(currentTeamId, forKey: "LCCertificateTeamId")
    }
    
    func checkAndSaveBundleId() {
        if DataManager.shared.model.multiLCStatus == 2 {
            let scheme = UserDefaults.lcAppUrlScheme() ?? ""
            LCUtils.appGroupUserDefault.set(Bundle.main.bundleIdentifier, forKey: "LCBundleID.\(scheme)")
        }
        
        if UserDefaults.standard.bool(forKey: "LCBundleIdChecked") {
            return
        }
        
        let task = SecTaskCreateFromSelf(nil)
        guard let value = SecTaskCopyValueForEntitlement(task, "application-identifier" as CFString, nil), let appIdentifier = value.takeRetainedValue() as? String else {
            errorInfo = "Unable to determine application-identifier"
            errorShow = true
            return
        }
        
        guard let bundleId = Bundle.main.bundleIdentifier else {
            return
        }
        
        var correctBundleId = ""
        if appIdentifier.count > 11 {
            let startIndex = appIdentifier.index(appIdentifier.startIndex, offsetBy: 11)
            correctBundleId = String(appIdentifier[startIndex...])
        }
        
        if(bundleId != correctBundleId) {
            errorInfo = "lc.settings.bundleIdMismatch %@ %@".localizeWithFormat(bundleId, correctBundleId)
            errorShow = true
        }
        UserDefaults.standard.set(true, forKey: "LCBundleIdChecked")
    }
    
    func checkGetTaskAllow() {
        let task = SecTaskCreateFromSelf(nil)
        guard let value = SecTaskCopyValueForEntitlement(task, "get-task-allow" as CFString, nil), (value.takeRetainedValue() as? NSNumber)?.boolValue ?? false else {
            errorInfo = "lc.settings.notDevCert".loc
            errorShow = true
            return
        }
    }
    
    func checkPrivateContainerBookmark() {
        if sharedModel.multiLCStatus == 2 {
            return
        }
        if LCUtils.appGroupUserDefault.object(forKey: "LCLaunchExtensionPrivateDocBookmark") != nil {
            return
        }
        
        guard let bookmark = LCUtils.bookmark(for: LCPath.docPath) else {
            errorInfo = "Failed to create bookmark for Documents folder?"
            errorShow = true
            return
        }
        LCUtils.appGroupUserDefault.set(bookmark, forKey: "LCLaunchExtensionPrivateDocBookmark")
    }
}
// MARK: - LiveFon-x Custom Studio
struct FonStudioHubView: View {
    @AppStorage("fon_theme_idx") private var themeIdx = 0
    @AppStorage("fon_glass") private var glass = true
    @State private var section = 0
    private let themes: [(name: String, color: Color, text: Color)] = [
        ("Белый", .white, .black), ("Голубой", .cyan, .black), ("Жёлтый", .yellow, .black),
        ("Зелёный", .green, .black), ("Фиолетовый", .purple, .white), ("Красный", .red, .white), ("Оранжевый", .orange, .black)
    ]
    var body: some View {
        let t = themes[min(themeIdx, themes.count - 1)]
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if glass { Circle().fill(t.color.opacity(0.22)).frame(width: 260, height: 260).blur(radius: 75).offset(x: -100, y: -220) }
                VStack(spacing: 12) {
                    Picker("Раздел", selection: $section) {
                        Text("Обои").tag(0); Text("Пароль").tag(1); Text("Звонилка").tag(2); Text("Темы").tag(3)
                    }
                    .pickerStyle(.segmented).padding(.horizontal)
                    if section == 0 { FonWallpaperTab(accent: t.color, btnText: t.text, glass: glass) }
                    else if section == 1 { FonPasscodeTab(accent: t.color, btnText: t.text, glass: glass) }
                    else if section == 2 { FonDialerTab(accent: t.color, btnText: t.text, glass: glass) }
                    else {
                        ScrollView {
                            VStack(spacing: 12) {
                                Toggle("Liquid Glass", isOn: $glass).tint(t.color).foregroundColor(.white).padding().background(Color.white.opacity(0.08)).cornerRadius(14)
                                ForEach(0..<themes.count, id: \.self) { i in
                                    Button { themeIdx = i } label: {
                                        HStack {
                                            Circle().fill(themes[i].color).frame(width: 22, height: 22)
                                            Text(themes[i].name).foregroundColor(.white).bold(); Spacer()
                                            if themeIdx == i { Image(systemName: "checkmark.circle.fill").foregroundColor(themes[i].color) }
                                        }
                                        .padding().background(Color.white.opacity(0.08)).cornerRadius(14)
                                    }
                                }
                            }
                            .padding()
                        }
                    }
                }
            }
            .navigationTitle("LiveFon-x Studio").preferredColorScheme(.dark)
        }
    }
}

struct FonWallpaperTab: View {
    let accent: Color; let btnText: Color; let glass: Bool
    @State private var clockText = "09:41"; @State private var subText = "LIVEFON-X"; @State private var snow = true; @State private var outURL: URL?
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 28).fill(LinearGradient(colors: [.black, accent.opacity(0.35)], startPoint: .top, endPoint: .bottom))
                    if snow {
                        TimelineView(.animation) { tl in
                            Canvas { ctx, sz in
                                let t = tl.date.timeIntervalSinceReferenceDate
                                for i in 0..<25 {
                                    let s = Double(i) * 19.7; let x = (sin(s) * 0.5 + 0.5) * sz.width
                                    let y = (t * 85 + s * 30).truncatingRemainder(dividingBy: sz.height)
                                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 4, height: 4)), with: .color(.white.opacity(0.85)))
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 28))
                    }
                    VStack(spacing: 6) { Text(clockText).font(.system(size: 50, weight: .bold)).foregroundColor(.white); Text(subText).font(.caption).bold().foregroundColor(accent); Spacer() }.padding(.top, 36)
                }
                .frame(width: 200, height: 360).overlay(RoundedRectangle(cornerRadius: 28).stroke(accent, lineWidth: 2))
                Toggle("Снег", isOn: $snow).tint(accent).foregroundColor(.white).padding(.horizontal)
                TextField("Часы", text: $clockText).textFieldStyle(.roundedBorder).padding(.horizontal)
                TextField("Подпись", text: $subText).textFieldStyle(.roundedBorder).padding(.horizontal)
                Button("ЭКСПОРТ ОБОЕВ") {
                    let out = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("LiveFonWall.plist")
                    if let d = try? PropertyListSerialization.data(fromPropertyList: ["Title": clockText, "Sub": subText], format: .xml, options: 0) { try? d.write(to: out); outURL = out }
                }
                .bold().foregroundColor(btnText).frame(maxWidth: .infinity).padding().background(accent).cornerRadius(14).padding(.horizontal)
                if let outURL { ShareLink(item: outURL) { Text("СОХРАНИТЬ В ФАЙЛЫ").bold().foregroundColor(btnText).frame(maxWidth: .infinity).padding().background(accent).cornerRadius(14).padding(.horizontal) } }
            }
        }
    }
}

struct FonPasscodeTab: View {
    let accent: Color; let btnText: Color; let glass: Bool
    @State private var icon = "bolt.fill"; @State private var radius: CGFloat = 35; @State private var name = "LiveFonPass"; @State private var outURL: URL?
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    ForEach(["1", "2", "3"], id: \.self) { n in
                        VStack(spacing: 2) { Text(n).font(.title3).bold().foregroundColor(.white); Image(systemName: icon).font(.system(size: 10)).foregroundColor(accent) }
                            .frame(width: 62, height: 62).background(Color.white.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: radius)).overlay(RoundedRectangle(cornerRadius: radius).stroke(accent, lineWidth: 1.5))
                    }
                }
                Picker("Иконка", selection: $icon) { Text("Молния").tag("bolt.fill"); Text("Огонь").tag("flame.fill"); Text("Корона").tag("crown.fill") }.pickerStyle(.segmented).padding(.horizontal)
                Picker("Форма", selection: $radius) { Text("Круг").tag(CGFloat(35)); Text("Квадрат").tag(CGFloat(14)) }.pickerStyle(.segmented).padding(.horizontal)
                TextField("Имя (.passthm)", text: $name).textFieldStyle(.roundedBorder).padding(.horizontal)
                Button("СКАЧАТЬ .PASSTHM") {
                    let out = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("\(name).passthm")
                    if let d = try? PropertyListSerialization.data(fromPropertyList: ["Name": name, "Icon": icon, "Radius": radius], format: .xml, options: 0) { try? d.write(to: out); outURL = out }
                }
                .bold().foregroundColor(btnText).frame(maxWidth: .infinity).padding().background(accent).cornerRadius(14).padding(.horizontal)
                if let outURL { ShareLink(item: outURL) { Text("СОХРАНИТЬ .PASSTHM").bold().foregroundColor(btnText).frame(maxWidth: .infinity).padding().background(accent).cornerRadius(14).padding(.horizontal) } }
            }
            .padding(.top)
        }
    }
}

struct FonDialerTab: View {
    let accent: Color; let btnText: Color; let glass: Bool
    @Environment(\.openURL) private var openURL
    @State private var num = ""; @State private var icon = "bolt.fill"; @State private var name = "LiveFonDialer"; @State private var outURL: URL?
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text(num.isEmpty ? "Набери номер" : num).font(.title2).bold().foregroundColor(.white); Spacer()
                    if !num.isEmpty { Button { num.removeLast() } label: { Image(systemName: "delete.left.fill").foregroundColor(accent) } }
                }
                .padding().background(Color.white.opacity(0.08)).cornerRadius(14).padding(.horizontal)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(keys, id: \.self) { k in
                        Button { num.append(k) } label: {
                            VStack(spacing: 2) { Text(k).font(.title3).bold().foregroundColor(.white); Image(systemName: icon).font(.system(size: 8)).foregroundColor(accent) }
                                .frame(width: 64, height: 64).background(Color.white.opacity(0.1)).clipShape(Circle()).overlay(Circle().stroke(accent.opacity(0.6), lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 36)
                Button { if let u = URL(string: "tel://\(num)") { openURL(u) } } label: { Image(systemName: "phone.fill").font(.title2).foregroundColor(btnText).frame(width: 64, height: 64).background(accent).clipShape(Circle()) }
                Button("СКАЧАТЬ .DIALTHM") {
                    let out = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("\(name).dialthm")
                    if let d = try? PropertyListSerialization.data(fromPropertyList: ["Name": name, "Icon": icon], format: .xml, options: 0) { try? d.write(to: out); outURL = out }
                }
                .bold().foregroundColor(btnText).frame(maxWidth: .infinity).padding().background(accent).cornerRadius(14).padding(.horizontal)
                if let outURL { ShareLink(item: outURL) { Text("СОХРАНИТЬ .DIALTHM").bold().foregroundColor(btnText).frame(maxWidth: .infinity).padding().background(accent).cornerRadius(14).padding(.horizontal) } }
            }
        }
    }
}

