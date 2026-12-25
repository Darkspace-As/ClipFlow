import SwiftUI
import UIKit
import Security
import ClipCore
import Intake

private enum NotionCredential {
    private static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "ClipFlow") + ".notion",
         kSecAttrAccount as String:"integration"]
    }
    static func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var result:CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary,&result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    static func set(_ secret:String?) throws {
        let status:OSStatus
        if let secret {
            let value:[String:Any] = [kSecValueData as String:Data(secret.utf8),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
            let code = SecItemUpdate(query as CFDictionary,value as CFDictionary)
            status = code == errSecItemNotFound ? SecItemAdd(query.merging(value){ _,x in x } as CFDictionary,nil) : code
        } else {
            status = SecItemDelete(query as CFDictionary)
            if status == errSecItemNotFound { return }
        }
        if status != errSecSuccess { throw Problem("钥匙串未完成更新，请解锁设备后重试。") }
    }
}

struct NoteSettings:View {
    @AppStorage("notion.parent") private var parent = ""
    @State private var token = ""
    @State private var draft = ""
    @State private var configured = false
    @State private var status = ""
    @State private var remove = false
    var body:some View {
        Form {
            Section {
                LabeledContent("Notion",value:configured ? "已配置，发送时校验" : "待配置")
                TextField("父页面 UUID（含短横线）",text:$draft).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField(configured ? "新令牌，留空沿用" : "内部连接令牌",text:$token)
                Button("保存本机配置") {
                    do {
                        guard let id = UUID(uuidString:draft.trimmingCharacters(in:.whitespacesAndNewlines)) else { throw Problem("请填写有效的页面 UUID。") }
                        if !token.isEmpty { try NotionCredential.set(token) }
                        guard NotionCredential.read() != nil else { throw Problem("请填写令牌。") }
                        parent = id.uuidString
                        configured = true
                        token = ""
                        status = "配置已保存，未发送内容"
                    } catch { status = error.localizedDescription }
                }
                if configured { Button("移除本机配置",role:.destructive) { remove = true } }
                if !status.isEmpty { Text(status).font(.callout) }
            } footer: {
                Text("使用你自己工作区的连接，授予父页面新增内容权限。仅在阅读页确认后创建文本子页。移除本机配置不撤销服务端权限。")
            }
            Section("其他目标") {
                Text("flomo 使用已安装应用的创建草稿入口，服务权限由对方决定。备忘录、飞书等使用系统分享菜单中实际可用的扩展。")
                Text("不自动发送个人笔记、原评论、Cookie 或附件。发送前请检查文本中已有的网址和个人信息。")
            }
        }.navigationTitle("文本连接")
            .onAppear { draft = parent; configured = NotionCredential.read() != nil && !parent.isEmpty }
            .confirmationDialog("清除本机令牌与父页面设置？",isPresented:$remove,titleVisibility:.visible) {
                Button("清除配置",role:.destructive) {
                    do { try NotionCredential.set(nil); parent = ""; draft = ""; token = ""; configured = false; status = "已移除" }
                    catch { status = error.localizedDescription }
                }
            }
    }
}
private final class NoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void) { completionHandler(nil) }
}
struct NotePreview:View {
    let clip:Clip
    @State private var note:NoteTransfer
    @AppStorage("notion.parent") private var parent = ""
    @State private var status = ""
    @State private var sharing = false
    @State private var confirm = false
    @State private var busy = false
    @State private var source = false
    @State private var personal = false
    @State private var result:UUID?
    init(clip:Clip) {
        self.clip = clip
        _note = State(initialValue:NoteTransfer(clip,source:false,personal:false))
    }
    var body:some View {
        Form {
            Section("检查并编辑要发送的文本") {
                TextEditor(text:$note.text).frame(minHeight:170)
                if let url = clip.original, !source {
                    Button("附加原文链接") { note.text += "\n\n" + url; source = true }
                }
                if !personal && (!clip.personal.notes.isEmpty || !clip.personal.highlights.isEmpty) {
                    Button("附加个人笔记与摘录") { note.text += "\n\n" + clip.personal.notes + "\n\n" + clip.personal.highlights; personal = true }
                }
            }
            Section("仅发送上方文本") {
                Button("系统分享 · 备忘录、飞书等") { sharing = true }
                Button("打开 flomo 草稿") {
                    do {
                        UIApplication.shared.open(try note.flomo(),options:[:]) { accepted in
                            status = accepted ? "已交给 flomo，请在对方应用确认保存。" : "未能打开 flomo，请确认已安装并有可用权限。"
                        }
                    } catch { status = error.localizedDescription }
                }
                if !parent.isEmpty { Button("在 Notion 创建子页") { confirm = true } }
                NavigationLink("配置连接") { NoteSettings() }
            }.disabled(note.text.isEmpty)
            if busy { ProgressView("正在提交…") }
            if !status.isEmpty { Text(status) }
            if let result { Text("页面 ID · " + result.uuidString).textSelection(.enabled) }
        }.navigationTitle("发送到笔记应用")
            .disabled(busy).interactiveDismissDisabled(busy)
            .sheet(isPresented:$sharing) { TextActivity(value:note.text) }
            .confirmationDialog("确认向 Notion 发送上方文本？",isPresented:$confirm,titleVisibility:.visible) {
                Button("发送") { send() }
            } message: {
                Text("父页面 " + parent + (pending ? "。上次请求状态未知，请先检查目标以免重复创建。" : "。服务会解析 Markdown。"))
            }
    }
    private var pending:Bool {
        UserDefaults.standard.string(forKey:note.deliveryKey(parent:parent)) == "pending"
    }
    private func send() {
        let key = note.deliveryKey(parent:parent)
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey:key), let id = UUID(uuidString:raw) {
            result = id; status = "本机已有相同发送记录，未重复提交。"; return
        }
        guard let secret = NotionCredential.read() else { status = "请重新配置令牌。"; return }
        busy = true
        result = nil
        Task {
            defer { busy = false }
            do {
                let request = try note.notion(parent:parent,token:secret)
                let config = URLSessionConfiguration.ephemeral
                config.httpCookieStorage = nil
                config.urlCredentialStorage = nil
                let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
                defer { session.finishTasksAndInvalidate() }
                defaults.set("pending",forKey:key)
                let (data,response) = try await session.data(for:request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if (400..<500).contains(code) { defaults.removeObject(forKey:key) }
                let id = try NoteTransfer.pageID(data,status:code)
                defaults.set(id.uuidString,forKey:key)
                result = id
                status = "Notion 已返回新页面，请核对内容排版。"
            } catch let problem as Problem { status = problem.message }
            catch { status = "请求中断，发送状态未知。请先检查目标页面再重试。" }
        }
    }
}
private struct TextActivity:UIViewControllerRepresentable {
    let value:String
    func makeUIViewController(context:Context) -> UIActivityViewController {
        UIActivityViewController(activityItems:[value],applicationActivities:nil)
    }
    func updateUIViewController(_ view:UIActivityViewController,context:Context) {}
}
