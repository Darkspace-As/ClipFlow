import SwiftUI
import ClipCore
import CoreImage

private struct PaperKey:EnvironmentKey {
    static var defaultValue = Color(uiColor:.systemGroupedBackground)
}
extension EnvironmentValues {
    var paper:Color {
        get { self[PaperKey.self] }
        set { self[PaperKey.self] = newValue }
    }
}
enum Palette:String,CaseIterable {
    case neutral = "浅色", dark = "深色", warm = "暖纸", green = "柔绿", blue = "雾蓝", cover = "封面取色", custom = "自定义", system = "跟随系统"
    var scheme:ColorScheme? {
        switch self { case .dark: return .dark; case .system: return nil; default: return .light }
    }
    func tint(hue:Double,cover:Color) -> Color {
        switch self {
        case .warm: return Color(red:0.54,green:0.32,blue:0.14)
        case .green: return Color(red:0.13,green:0.42,blue:0.32)
        case .blue: return Color(red:0.13,green:0.39,blue:0.61)
        case .cover: return cover
        case .custom: return Color(hue:hue,saturation:0.83,brightness:0.52)
        case .dark: return .mint
        default: return Color("Accent")
        }
    }
    func paper(hue:Double,cover:Color) -> Color {
        switch self {
        case .warm: return Color(red:0.98,green:0.95,blue:0.89)
        case .green: return Color(red:0.91,green:0.96,blue:0.92)
        case .blue: return Color(red:0.91,green:0.95,blue:0.98)
        case .cover,.custom: return tint(hue:hue,cover:cover).opacity(0.09)
        default: return Color(uiColor:.systemGroupedBackground)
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
private struct FlowGlassModifier:ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var reduce
    func body(content:Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:30,style:.continuous)
        if reduce { content.background(Color(uiColor:.secondarySystemGroupedBackground),in:shape).overlay(shape.stroke(.secondary.opacity(0.24))) }
        else {
            #if compiler(>=6.2)
            if #available(iOS 26.0,*) { content.glassEffect(SwiftUI.Glass.regular,in:shape) }
            else { content.background(.regularMaterial,in:shape) }
            #else
            content.background(.regularMaterial,in:shape)
            #endif
        }
    }
}
extension View {
    func flowGlass() -> some View { modifier(FlowGlassModifier()) }
}

struct AppearancePreferences:View {
    @Environment(\.paper) var paper
    @AppStorage("theme") var theme = Palette.neutral
    @AppStorage("customHue") var hue = 0.51
    @AppStorage("layout") var layout = LayoutStyle.cards
    @AppStorage("folderColumns") var folder = 2
    @AppStorage("galleryColumns") var gallery = 3
    @AppStorage("cardLength") var length = 200
    @AppStorage("cardPictures") var pictures = 3
    @AppStorage("cardAuthor") var author = true
    @State private var reset = false
    var body:some View {
        Form {
            Section("外观") {
                VStack(alignment:.leading,spacing:12) {
                    Label("摘存",systemImage:"bookmark.fill").font(.title3.bold()).foregroundStyle(.tint)
                    Text("收藏与分类").font(.headline)
                    Text("预览 · 正文与阅读主题可单独设置").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).padding().background(paper,in:RoundedRectangle(cornerRadius:16))
                Picker("主题",selection:$theme) { ForEach(Palette.allCases,id:\.self) { Text($0.rawValue).tag($0) } }
                if theme == .custom { Slider(value:$hue,in:0...1) { Text("色相") } }
                if theme == .cover { Text("从最近一条含本机图片的收藏中取色。没有可用图片时显示青色。").font(.footnote) }
            }
            Section("布局") {
                Picker("收藏",selection:$layout) { ForEach(LayoutStyle.allCases,id:\.self) { Text($0.rawValue).tag($0) } }
                Stepper("文件夹 \(folder) 列",value:$folder,in:1...4)
                Stepper("宫格与图库 \(gallery) 列",value:$gallery,in:1...6)
            }
            Section {
                Stepper("摘要 \(length) 字",value:$length,in:0...1000,step:50)
                Stepper("最多预览 \(pictures) 张图",value:$pictures,in:0...9)
                Toggle("显示作者",isOn:$author)
            } footer: { Text("只调整卡片预览。原始正文与导出资源保持完整。") }
            Button("还原外观和卡片偏好") { reset = true }
                .confirmationDialog("恢复这页的默认值？",isPresented:$reset,titleVisibility:.visible) {
                    Button("恢复",role:.destructive) {
                        theme = .neutral; hue = 0.51; layout = .cards; folder = 2; gallery = 3
                        length = 200; pictures = 3; author = true
                    }
                }
        }.navigationTitle("外观与浏览")
    }
}
