import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Intake

/// Derive a searchable summary from a single GPX 1.1 route or track.
/// No links are opened. Coordinates and timestamps stay in the original file.
struct TrailFile {
    static let limit = 8 << 20
    let title:String
    let allTrails:Bool
    let points:Int
    let sections:Int
    let metres:Int

    init?(_ data:Data) {
        guard data.count <= Self.limit, let xml = String(data:data,encoding:.utf8),
              !xml.contains("\0"), !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { return nil }
        let parser = XMLParser(data:data)
        let reader = RouteReader()
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil, !reader.invalid,
              reader.routes == 1, reader.points >= 2, reader.length > 0 else { return nil }
        title = reader.routeName ?? reader.name ?? "GPX 路线"
        allTrails = reader.brand && reader.providerLink
        points = reader.points
        sections = reader.sections
        metres = Int(reader.length.rounded())
    }

    func apply(to clip:inout Clip) {
        clip.platform = allTrails ? "AllTrails" : "本机"
        clip.sourceKind = "旅行"
        clip.title = title
        clip.provenance = "用户导入 GPX"
        clip.adapter = "gpx/1"
        clip.markdown = "路线点数 · \(points)\n\n分段 · \(sections)\n\n按相邻点估算的水平距离 · 约 \(metres) 米"
        clip.bodyResult = .partial
        clip.warnings.append("仅解析 GPX 文件，未向网站核实路线。原件包含坐标，导出或上传前请确认分享范围。")
    }
}

private final class RouteReader:NSObject, XMLParserDelegate {
    private var path = [String]()
    private var text = ""
    private var previous:(Double,Double)?
    private var segmentPoints = 0
    fileprivate var invalid = false, brand = false, providerLink = false
    fileprivate var points = 0, sections = 0, routes = 0
    fileprivate var length = 0.0
    fileprivate var routeName:String?, name:String?

    private func reject(_ parser:XMLParser) {
        invalid = true
        parser.abortParsing()
    }

    func parser(_ parser:XMLParser, didStartElement elementName:String, namespaceURI:String?,
                qualifiedName qName:String?, attributes attrs:[String:String]) {
        guard path.count < 32 else { reject(parser); return }
        path.append(namespaceURI == "http://www.topografix.com/GPX/1/1" ? elementName : "-")
        text = ""
        if path.count == 1 {
            guard path == ["gpx"], attrs["version"] == "1.1" else { reject(parser); return }
            brand = attrs["creator"] == "AllTrails.com"
        }
        if path == ["gpx","metadata","link"],
           let address = attrs["href"], let url = URL(string:address), url.web,
           ["www.alltrails.com","alltrails.com"].contains(url.host), url.port == nil {
            providerLink = true
        }
        if path == ["gpx","rte"] || path == ["gpx","trk"] {
            routes += 1
            guard routes == 1 else { reject(parser); return }
        }
        if path == ["gpx","rte"] || path == ["gpx","trk","trkseg"] {
            sections += 1
            previous = nil
            segmentPoints = 0
        }
        guard path == ["gpx","rte","rtept"] || path == ["gpx","trk","trkseg","trkpt"] else { return }
        guard points < 100_000, let a = attrs["lat"].flatMap(Double.init),
              let b = attrs["lon"].flatMap(Double.init), (-90...90).contains(a), (-180...180).contains(b)
        else { reject(parser); return }
        let x = a * .pi / 180, y = b * .pi / 180
        if let (p,q) = previous {
            let s = sin((x-p)/2), t = sin((y-q)/2)
            let h = s*s + cos(x)*cos(p)*t*t
            length += 12_742_000 * asin(sqrt(min(1,max(0,h))))
        }
        previous = (x,y)
        points += 1
        segmentPoints += 1
    }

    func parser(_ parser:XMLParser, foundCharacters string:String) {
        if path.count == 3, path.last == "name", text.utf8.count < 2048 { text += string }
    }
    func parser(_ parser:XMLParser, foundCDATA data:Data) {
        self.parser(parser,foundCharacters:String(decoding:data,as:UTF8.self))
    }
    func parser(_ parser:XMLParser, didEndElement elementName:String, namespaceURI:String?, qualifiedName qName:String?) {
        guard !path.isEmpty else { reject(parser); return }
        defer { path.removeLast(); text = "" }
        if (path == ["gpx","rte"] || path == ["gpx","trk","trkseg"]) && segmentPoints < 2 {
            reject(parser)
            return
        }
        guard path.count == 3, path.last == "name", text.utf8.count <= 2048 else { return }
        let label = text.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        guard !label.isEmpty, label.count <= 160, !label.contains("<"), !label.contains("](") else { return }
        if path[1] == "metadata" { name = label }
        if path[1] == "rte" || path[1] == "trk" { routeName = label }
    }
}
