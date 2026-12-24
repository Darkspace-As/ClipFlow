import SwiftUI
import Security
import LocalAuthentication
import ClipCore
import Intake
import AppIntents

struct OpenInboxIntent:AppIntent {
    static let title:LocalizedStringResource = "打开摘存并收录"
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static let supportedModes: IntentModes = .foreground(.immediate)
    #endif
    @available(iOS, introduced: 16.0, deprecated: 26.0)
    static let openAppWhenRun = true
    @Parameter(title:"链接或文字") var text:String
    @MainActor func perform() async throws -> some IntentResult {
        let inbox = try Inbox.shared()
        let links = Inbox.links(text)
        if links.isEmpty { try inbox.enqueue(text) }
        else { for link in links { try inbox.enqueue(links.count == 1 ? text : link,link:link) } }
        NotificationCenter.default.post(name:.inboxUpdated,object:nil)
        return .result()
    }
}
extension Notification.Name {
    static let inboxUpdated = Notification.Name("ClipFlow.inboxUpdated")
}
private enum SchemeToken {
    static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "ClipFlow") + ".scheme",
         kSecAttrAccount as String:"add"]
    }
    static func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var result:CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary,&result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    static func rotate() throws {
        let value = Data(UUID().uuidString.utf8)
        let changes:[String:Any] = [kSecValueData as String:value,
                                    kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var code = SecItemUpdate(query as CFDictionary,changes as CFDictionary)
        if code == errSecItemNotFound { code = SecItemAdd(query.merging(changes){ _,a in a } as CFDictionary,nil) }
        if code != errSecSuccess { throw Problem("未能保存调用令牌。请先解锁设备再试。") }
    }
    static func revoke() throws {
        let code = SecItemDelete(query as CFDictionary)
        if code != errSecSuccess && code != errSecItemNotFound { throw Problem("撤销未完成，请重试。") }
    }
}
extension Store {
    func route(_ url:URL) {
        let enabled = UserDefaults.standard.bool(forKey:"schemeEnabled")
        let token = enabled && url.host == "add" ? SchemeToken.read() : nil
        guard let route = CaptureRoute.parse(url,enabled:enabled,token:token) else {
            alert = enabled ? "链接或调用令牌无效，请检查调用参数。" : "请在「快捷与自动化」开启 URL 调用。"
            return
        }
        switch route {
        case .add(let value):
            do { try add(value); go(.inbox) } catch { alert = error.localizedDescription }
        case .open(let id): openIndexed(id)
        case .search(let value): query = value; go(.search)
        }
    }
    func openIndexed(_ id:UUID) {
        perform {
            try await self.refresh()
            guard let row = self.items.first(where:{ $0.item == id }) else { throw Problem("收藏已隐藏、已移除或不在本机。") }
            self.open(row)
        }
    }
}
struct SchemePreferences:View {
    @AppStorage("schemeEnabled") var enabled = false
    @State private var hasToken = false
    @State private var message = ""
    @State private var confirm = false
    var body:some View {
        Form {
            Section("快捷指令") {
                Text("iOS 18 及以上可在控制中心添加「摘存收录」。收录框输入 / 可查看命令。")
                Text("「将链接或文字加入摘存」先存入共享队列，下次打开处理。「打开摘存并收录」会让应用进入前台。两者都需要可用的 App Group。")
                Text("可在系统支持的操作按钮、轻点背面或辅助触控中选择运行你创建的快捷指令。")
            }
            Section {
                Toggle("允许 URL 调用",isOn:$enabled)
                if enabled {
                    Text("clipflow://open?id=收藏的UUID\nclipflow://search?q=关键词\nclipflow://add?url=编码后的网址&token=调用令牌")
                        .font(.callout.monospaced()).textSelection(.enabled)
                    Button(hasToken ? "更换令牌" : "生成调用令牌") {
                        if hasToken { confirm = true } else { rotate() }
                    }
                    if hasToken {
                        Button("复制令牌，60 秒后过期清除剪贴板") {
                            guard let value = SchemeToken.read() else { message = "无法读取，请先解锁。"; return }
                            UIPasteboard.general.setItems([["public.utf8-plain-text":value]],options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(60)])
                            message = "已复制到本机剪贴板"
                        }
                        Button("撤销存入权限",role:.destructive) {
                            do { try SchemeToken.revoke(); hasToken = false; message = "令牌已撤销" }
                            catch { message = error.localizedDescription }
                        }
                    }
                    if !message.isEmpty { Text(message) }
                }
            } footer: { Text("仅存入需要令牌。调用地址可能保留在其他应用的历史中，请只交给你信任的快捷指令。") }
        }.onAppear { hasToken = SchemeToken.read() != nil }.navigationTitle("系统入口")
            .confirmationDialog("更换后原来的存入令牌立即失效",isPresented:$confirm,titleVisibility:.visible) {
                Button("更换",role:.destructive,action:rotate)
            }
    }
    func rotate() {
        do { try SchemeToken.rotate(); hasToken = true; message = "新令牌已存入本机钥匙串" }
        catch { message = error.localizedDescription }
    }
}
struct UnlockPage:View {
    @Binding var unlocked:Bool
    @State private var message = ""
    @State private var trying = false
    var body:some View {
        ContentUnavailableView {
            Label("摘存已锁定",systemImage:"lock.fill")
        } description:{ Text(message) } actions:{
            Button("解锁") { Task { await verify() } }.buttonStyle(.borderedProminent).disabled(trying)
        }.task { await verify() }
    }
    func verify() async {
        guard !trying else { return }
        trying = true
        defer { trying = false }
        do { unlocked = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"查看收藏和个人资料") }
        catch { message = "未解锁。请检查系统密码或生物识别设置，随后重试。" }
    }
}
struct LockSettings:View {
    @AppStorage("lockEnabled") var enabled = false
    @State private var message = ""
    var body:some View {
        Form {
            Section {
                Toggle("应用锁",isOn:Binding(get:{ enabled },set:{ target in
                    Task {
                        do {
                            if try await LAContext().evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"更改摘存应用锁") {
                                enabled = target
                                message = target ? "下次从后台返回需重新解锁" : "应用锁已关闭"
                            }
                        } catch { message = "未更改。请先配置设备密码并完成验证。" }
                    }
                }))
                if !message.isEmpty { Text(message) }
            } footer:{
                Text("锁定后暂停 Spotlight 并解除小组件关联。分享扩展仍可接收内容。此设置不加密已导出的文件或备份。")
            }
        }.navigationTitle("应用锁")
    }
}
