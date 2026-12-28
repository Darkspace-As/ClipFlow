import SwiftUI
import UIKit
import ClipCore
import CoreImage

enum FlowTheme:String, CaseIterable {
    case glass = "浮光", focus = "留白", paper = "素纸", stream = "脉动"
    var subtitle:String {
        switch self {
        case .glass: return "悬浮导航 · 双列瀑布流"
        case .focus: return "薄荷光晕 · 日期时间线"
        case .paper: return "暖纸衬线 · 长文书目"
        case .stream: return "来源优先 · 信息流"
        }
    }
    var layout:LayoutStyle {
        switch self {
        case .glass: return .waterfall
        case .paper: return .list
        case .focus: return .timeline
        default: return .cards
        }
    }
    var design:Font.Design { self == .paper ? .serif : .default }
    var radius:CGFloat {
        switch self { case .glass: return 14; case .focus: return 27; case .paper: return 5; case .stream: return 13 }
    }
    var canvas:Color {
        switch self {
        case .glass: return .flow(0xF1F1F6,0x101014)
        case .focus: return .flow(0xF8F8F4,0x141A18)
        case .paper: return .flow(0xF9F6EE,0x211D19)
        case .stream: return .flow(0xFFFFFF,0x0C141D)
        }
    }
    var panel:Color {
        switch self {
        case .glass: return .flow(0xFFFFFF,0x202025)
        case .focus: return .flow(0xFFFFFF,0x232927)
        case .paper: return .flow(0xF3EEDF,0x2D2822)
        case .stream: return .flow(0xF2F7FB,0x162331)
        }
    }
    var accent:Color {
        switch self {
        case .glass: return .flow(0x007AFF,0x67AFFF)
        case .focus: return .flow(0x247960,0x87D9BF)
        case .paper: return .flow(0x88512F,0xE5B388)
        case .stream: return .flow(0x006ABB,0x65BBFF)
        }
    }
    static func migrate(_ defaults:UserDefaults = .standard) {
        guard defaults.object(forKey:"flow.family") == nil else { return }
        let old = defaults.string(forKey:"theme")
        let mode:FlowMode = old == "深色" ? .dark : (old == nil || old == "跟随系统" ? .system : .light)
        defaults.set(mode.rawValue,forKey:"flow.mode")
        defaults.set(old.flatMap(Palette.init(rawValue:))?.rawValue ?? Palette.automatic.rawValue,forKey:"flow.accent")
        defaults.set((old == "暖纸" ? FlowTheme.paper : .glass).rawValue,forKey:"flow.family")
    }
}
enum FlowMode:String,CaseIterable {
    case system = "跟随系统", light = "浅色", dark = "深色"
    var scheme:ColorScheme? { self == .system ? nil : (self == .light ? .light : .dark) }
}
extension Color {
    static func flow(_ light:Int,_ dark:Int) -> Color {
        Color(uiColor:UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red:CGFloat(v >> 16)/255,green:CGFloat((v >> 8) & 255)/255,blue:CGFloat(v & 255)/255,alpha:1)
        })
    }
}
private struct FamilyKey:EnvironmentKey { static let defaultValue = FlowTheme.glass }
private struct AccentKey:EnvironmentKey { static let defaultValue = FlowTheme.glass.accent }
extension EnvironmentValues {
    var flowTheme:FlowTheme {
        get { self[FamilyKey.self] }
        set { self[FamilyKey.self] = newValue }
    }
    var flowAccent:Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
    var paper:Color { flowTheme.canvas }
}
enum Palette:String, CaseIterable {
    case automatic = "主题默认", warm = "暖纸", green = "柔绿", blue = "雾蓝", cover = "封面取色", custom = "自定义"
    func tint(_ theme:FlowTheme,hue:Double,cover:Color,scheme:ColorScheme) -> Color {
        switch self {
        case .automatic: return theme.accent
        case .warm: return FlowTheme.paper.accent
        case .green: return .flow(0x216B52,0x83DEAC)
        case .blue: return .flow(0x21639C,0x95D0FF)
        case .cover: return scheme == .dark ? Color(uiColor:UIColor(cover).lighterFlow) : cover
        case .custom: return Color(hue:hue,saturation:scheme == .dark ? 0.46 : 0.88,brightness:scheme == .dark ? 0.98 : 0.45)
        }
    }
    static func sample(_ file:URL) async -> Color {
        await Task.detached(priority:.utility) {
            guard let image = CIImage(contentsOf:file), image.extent.isFiniteRect,
                  let result = CIFilter(name:"CIAreaAverage",parameters:[kCIInputImageKey:image,
                    kCIInputExtentKey:CIVector(cgRect:image.extent)])?.outputImage else { return Color.teal }
            var rgba = [UInt8](repeating:0,count:4)
            CIContext().render(result,toBitmap:&rgba,rowBytes:4,bounds:CGRect(x:0,y:0,width:1,height:1),format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
            let scale = 0.54 / Double(max(40,rgba[0],rgba[1],rgba[2]))
            return Color(red:Double(rgba[0])*scale,green:Double(rgba[1])*scale,blue:Double(rgba[2])*scale)
        }.value
    }
}
private extension CGRect {
    var isFiniteRect:Bool { !isEmpty && !isInfinite && !isNull }
}

private extension UIColor {
    var lighterFlow:UIColor {
        var h:CGFloat = 0, s:CGFloat = 0, b:CGFloat = 0, a:CGFloat = 0
        guard getHue(&h,saturation:&s,brightness:&b,alpha:&a) else { return .systemTeal }
        return UIColor(hue:h,saturation:min(0.42,s),brightness:0.97,alpha:1)
    }
}
private struct FlowGlassModifier:ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var reduce
    @Environment(\.flowTheme) private var family
    func body(content:Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:30,style:.continuous)
        if reduce { content.background(family.panel,in:shape).overlay(shape.stroke(.secondary.opacity(0.13))) }
        else {
            #if compiler(>=6.2)
            if #available(iOS 26.0,*) { content.glassEffect(SwiftUI.Glass.regular.interactive(),in:shape) }
            else { content.background(.ultraThinMaterial,in:shape).overlay(shape.stroke(.white.opacity(0.46))).shadow(color:.black.opacity(0.1),radius:10,y:4) }
            #else
            content.background(.ultraThinMaterial,in:shape).overlay(shape.stroke(.white.opacity(0.46))).shadow(color:.black.opacity(0.1),radius:10,y:4)
            #endif
        }
    }
}
extension View {
    func flowGlass() -> some View { modifier(FlowGlassModifier()) }
}

struct ThemePreferences:View {
    @AppStorage("flow.family") var family = FlowTheme.glass
    @AppStorage("flow.mode") var mode = FlowMode.system
    @AppStorage("flow.accent") var accent = Palette.automatic
    @AppStorage("customHue") var hue = 0.51
    var body:some View {
        Form {
            Section {
                ForEach(FlowTheme.allCases,id:\.self) { item in
                    Button { family = item } label: {
                        HStack(spacing:14) {
                            ThemeSample(item:item)
                            VStack(alignment:.leading,spacing:5) {
                                Text(item.rawValue).font(.system(.headline,design:item.design))
                                Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if item == family {
                                Image(systemName:"checkmark.circle.fill").foregroundStyle(.tint)
                            }
                        }.padding(.vertical,5).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityIdentifier("theme." + item.rawValue)
                        .accessibilityAddTraits(item == family ? .isSelected : [])
                }
            }
            Section {
                Picker("明暗",selection:$mode) {
                    ForEach(FlowMode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Picker("强调色",selection:$accent) {
                    ForEach(Palette.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                if accent == .custom { Slider(value:$hue,in:0...1) { Text("色相") } }
            }
        }.navigationTitle("界面主题").flowPage()
    }
}
private struct ThemeSample:View {
    let item:FlowTheme
    var body:some View {
        VStack(spacing:4) {
            if item == .glass {
                HStack(alignment:.top,spacing:4) {
                    ForEach(0..<2,id:\.self) { col in
                        VStack(spacing:4) {
                            ForEach(0..<2,id:\.self) { row in
                                RoundedRectangle(cornerRadius:3).fill(item.accent.opacity(row == col ? 0.55 : 0.2))
                                    .frame(height:row == col ? 26 : 13)
                            }
                        }
                    }
                }
                HStack { Capsule().fill(item.panel); Circle().fill(item.accent) }.frame(height:8)
            } else {
                ForEach(0..<2,id:\.self) { _ in
                    HStack(spacing:4) {
                        if item == .focus { Circle().frame(width:4); symbol }
                        if item == .stream { symbol }
                        VStack(alignment:.leading,spacing:3) {
                            Capsule().frame(height:3)
                            Capsule().opacity(0.32).frame(width:23,height:2)
                            if item == .paper { Capsule().opacity(0.32).frame(height:2) }
                        }
                        if item == .paper { symbol }
                    }.padding(5).background(item.panel,in:RoundedRectangle(cornerRadius:item.radius/3))
                }
            }
        }.padding(8).frame(width:88,height:76).background(item.canvas,in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(.secondary.opacity(0.14))).accessibilityHidden(true)
    }
    private var symbol:some View {
        RoundedRectangle(cornerRadius:item == .stream ? 7 : 2).fill(item.accent.opacity(0.6)).frame(width:13,height:13)
    }
}
private struct FlowPage:ViewModifier {
    @Environment(\.flowTheme) var family
    func body(content:Content) -> some View {
        content.scrollContentBackground(.hidden).background(family.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
    }
}
extension View {
    func flowPage() -> some View { modifier(FlowPage()) }
}
struct AppearancePreferences:View {
    @AppStorage("flow.family") var family = FlowTheme.glass
    @AppStorage var layout:String
    init(theme:FlowTheme) {
        _layout = AppStorage(wrappedValue:"","flow.layout." + theme.rawValue)
    }
    @AppStorage("folderColumns") var folder = 2
    @AppStorage("galleryColumns") var gallery = 3
    @AppStorage("cardLength") var length = 200
    @AppStorage("cardPictures") var pictures = 3
    @AppStorage("cardAuthor") var author = true
    @AppStorage("flow.colorPlatforms") private var colorPlatforms = true
    @State private var reset = false
    var body:some View {
        Form {
            Section("布局") {
                Picker("收藏",selection:$layout) {
                    Text("跟随主题 · " + family.layout.rawValue).tag("")
                    ForEach(LayoutStyle.allCases,id:\.self) { Text($0.rawValue).tag($0.rawValue) }
                }
                Stepper("文件夹 \(folder) 列",value:$folder,in:1...4)
                Stepper("宫格与图库 \(gallery) 列",value:$gallery,in:1...6)
            }
            Section("内容预览") {
                Stepper("摘要 \(length) 字",value:$length,in:0...1000,step:50)
                Stepper("最多预览 \(pictures) 张图",value:$pictures,in:0...9)
                Toggle("显示作者",isOn:$author)
                Toggle("彩色平台图标",isOn:$colorPlatforms)
            }
            Button("还原布局与卡片偏好") { reset = true }
                .confirmationDialog("恢复布局和预览的默认值？",isPresented:$reset,titleVisibility:.visible) {
                    Button("恢复",role:.destructive) {
                        layout = ""; folder = 2; gallery = 3; length = 200; pictures = 3; author = true; colorPlatforms = true
                    }
                }
        }.navigationTitle("布局与卡片").flowPage()
    }
}

enum IconCollection:String, CaseIterable {
    case minimal = "极简", vivid = "多彩", pastel = "淡彩", geometry = "几何"
    var icons:[FlowIcon] {
        switch self {
        case .minimal: return [.init(0,"青签"),.init(1,"回形针"),.init(2,"叠页"),.init(3,"收件匣")]
        case .vivid: return [.init(4,"霓虹"),.init(5,"绸带"),.init(6,"极光"),.init(7,"日落")]
        case .pastel: return [.init(8,"薄荷"),.init(9,"星笺"),.init(10,"杏橙"),.init(11,"晴空")]
        case .geometry: return [.init(12,"双环"),.init(13,"四象"),.init(14,"折角"),.init(15,"方糖")]
        }
    }
}
struct FlowIcon:Identifiable {
    let id:Int
    let title:String
    init(_ id:Int,_ title:String) { self.id = id; self.title = title }
    var preview:String { String(format:"Flow%02d",id) }
    var alternate:String? { id == 0 ? nil : preview }
    func tile(_ size:CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius:size * 0.225,style:.continuous)
        return Image(preview).resizable().frame(width:size,height:size).clipShape(shape)
            .overlay(shape.strokeBorder(.secondary.opacity(0.15))).accessibilityHidden(true)
    }
}
@MainActor struct IconPreferences:View {
    @Environment(\.scenePhase) private var phase
    @State private var current = UIApplication.shared.alternateIconName
    @State private var pending:Int?
    @State private var failure:String?
    var body:some View {
        List {
            ForEach(IconCollection.allCases,id:\.self) { collection in
                NavigationLink {
                    choices(collection)
                } label: {
                    HStack(spacing:14) {
                        HStack(spacing:4) {
                            ForEach(collection.icons) { $0.tile(26) }
                        }
                        Text(collection.rawValue).font(.headline)
                        Spacer()
                        if collection.icons.contains(where:{ $0.alternate == current }) {
                            Image(systemName:"checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel("当前图标")
                        }
                    }.padding(.vertical,8)
                }.accessibilityIdentifier("icons." + collection.rawValue)
            }
        }.navigationTitle("应用图标").flowPage()
            .onChange(of:phase) { _,next in
                if next == .active { current = UIApplication.shared.alternateIconName }
            }
    }
    private func choices(_ collection:IconCollection) -> some View {
        List(collection.icons) { icon in
            Button { apply(icon) } label: {
                HStack(spacing:16) {
                    icon.tile(64)
                    Text(icon.title).font(.headline)
                    if icon.id == 0 { Text("默认").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    if pending == icon.id { ProgressView() }
                    else if icon.alternate == current {
                        Image(systemName:"checkmark.circle.fill").foregroundStyle(.tint)
                    }
                }.padding(.vertical,8).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(pending != nil)
                .accessibilityAddTraits(icon.alternate == current ? .isSelected : [])
                .accessibilityIdentifier("icon." + icon.preview)
        }.navigationTitle(collection.rawValue).flowPage()
            .alert("无法更换图标",isPresented:Binding(get:{ failure != nil },set:{ if !$0 { failure = nil } })) {
                Button("好",role:.cancel) {}
            } message: { Text(failure ?? "") }
    }
    private func apply(_ icon:FlowIcon) {
        let app = UIApplication.shared
        guard pending == nil, app.alternateIconName != icon.alternate else { return }
        guard app.supportsAlternateIcons else { failure = "当前设备或安装包不支持切换图标。"; return }
        pending = icon.id
        app.setAlternateIconName(icon.alternate) { error in
            let message = error?.localizedDescription
            Task { @MainActor in
                pending = nil
                current = UIApplication.shared.alternateIconName
                failure = message
            }
        }
    }
}

struct FlowPressStyle:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(reduce ? nil : .spring(duration:0.26,bounce:0.26),value:configuration.isPressed)
    }
}
