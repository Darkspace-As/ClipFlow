import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Intake

/// Derive a searchable summary from one GPX 1.1 track/route or KML 2.2 line.
/// No links are opened. Coordinates and timestamps stay in the original file.
struct TrailFile {
    static let limit = 8 << 20
    let title:String
    let allTrails:Bool
    let points:Int
    let sections:Int
    let metres:Int

    let format:String

    init?(_ data:Data, format:String = "gpx") {
        guard ["gpx","kml"].contains(format), data.count <= Self.limit, let xml = String(data:data,encoding:.utf8),
              !xml.contains("\0"), !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { return nil }
        let parser = XMLParser(data:data)
        let reader = RouteReader()
        reader.kml = format == "kml"
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil, !reader.invalid,
              reader.routes == 1, reader.points >= 2, reader.length > 0 else { return nil }
        self.format = format
        title = reader.routeName ?? reader.name ?? (format.uppercased() + " 路线")
        allTrails = reader.brand && reader.providerLink
        points = reader.points
        sections = reader.sections
        metres = Int(reader.length.rounded())
    }

    func apply(to clip:inout Clip) {
        clip.platform = allTrails ? "AllTrails" : "本机"
        clip.sourceKind = "旅行"
        clip.title = title
        clip.provenance = "用户导入 " + format.uppercased()
        clip.adapter = format + "/1"
        clip.markdown = "路线点数 · \(points)\n\n分段 · \(sections)\n\n按相邻点估算的水平距离 · 约 \(metres) 米"
        clip.bodyResult = .partial
        clip.warnings.append("仅解析 \(format.uppercased()) 文件，未向网站核实路线。原件包含坐标，导出或上传前请确认分享范围。")
    }
}

private final class RouteReader:NSObject, XMLParserDelegate {
    private var path = [String]()
    private var text = ""
    private var previous:(Double,Double)?
    private var segmentPoints = 0
    fileprivate var invalid = false, brand = false, providerLink = false
    fileprivate var kml = false
    private var placemarkName:String?
    private var hasLine = false
    private var coordinatesSeen = false
    private var collecting = false
    private var token = ""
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
        if kml {
            path.append(namespaceURI == "http://www.opengis.net/kml/2.2" ? elementName : "-")
            beginKML(parser)
            return
        }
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
        appendPoint(parser,latitude:attrs["lat"].flatMap(Double.init),longitude:attrs["lon"].flatMap(Double.init))
    }

    private func appendPoint(_ parser:XMLParser,latitude:Double?,longitude:Double?) {
        guard points < 100_000, let a = latitude, let b = longitude,
              (-90...90).contains(a), (-180...180).contains(b)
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

    // Only a Placemark with a LineString supplies a route. Waypoints,
    // external styles and popup HTML never supply titles or coordinates.
    private func beginKML(_ parser:XMLParser) {
        text = ""
        if collecting || (path.count == 1 && path != ["kml"]) ||
            ["NetworkLink","NetworkLinkControl","Polygon"].contains(path.last ?? "") {
            reject(parser)
            return
        }
        let placemark = ["kml","Document","Placemark"]
        if path == placemark {
            hasLine = false
            placemarkName = nil
        }
        if path.last == "LineString" {
            guard path == placemark + ["LineString"] || path == placemark + ["MultiGeometry","LineString"] else {
                reject(parser)
                return
            }
            if !hasLine { routes += 1 }
            guard routes == 1 else { reject(parser); return }
            hasLine = true
            coordinatesSeen = false
            sections += 1
            segmentPoints = 0
            previous = nil
        }
        if path.suffix(2).elementsEqual(["LineString","coordinates"]) {
            guard !coordinatesSeen else { reject(parser); return }
            coordinatesSeen = true
            collecting = true
        }
    }

    // XML callbacks can split a coordinate anywhere, even in the exponent.
    private func finishPoint(_ parser:XMLParser) {
        guard !token.isEmpty else { return }
        let values = token.split(separator:",",omittingEmptySubsequences:false)
        guard values.count == 2 || (values.count == 3 && Double(values[2])?.isFinite == true) else {
            reject(parser)
            return
        }
        appendPoint(parser,latitude:Double(values[1]),longitude:Double(values[0]))
        token = ""
    }

    private func endKML(_ parser:XMLParser) {
        if collecting {
            finishPoint(parser)
            collecting = false
        }
        if path.last == "LineString" && (!coordinatesSeen || segmentPoints < 2) { reject(parser); return }
        if path == ["kml","Document","Placemark"], hasLine { routeName = placemarkName }
        if path == ["kml","Document","description"] {
            let marker = text.trimmingCharacters(in:.whitespacesAndNewlines)
            brand = marker == "Generated by AllTrails https://www.alltrails.com/"
            providerLink = brand
        }
        if path == ["kml","Document","name"] { name = label }
        if path == ["kml","Document","Placemark","name"] { placemarkName = label }
    }

    private var label:String? {
        guard text.utf8.count <= 2048 else { return nil }
        let value = text.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        guard !value.isEmpty, value.count <= 160, !value.contains("<"), !value.contains("](") else { return nil }
        return value
    }

    func parser(_ parser:XMLParser, foundCharacters string:String) {
        if collecting {
            for c in string {
                if c.isWhitespace { finishPoint(parser) }
                else if token.utf8.count < 128 { token.append(c) }
                else { reject(parser) }
                if invalid { return }
            }
            return
        }
        if kml {
            if (path.last == "name" || path.last == "description"), text.utf8.count <= 2048 {
                text += string.prefix(2049)
            }
            return
        }
        if path.count == 3, path.last == "name", text.utf8.count < 2048 { text += string }
    }
    func parser(_ parser:XMLParser, foundCDATA data:Data) {
        self.parser(parser,foundCharacters:String(decoding:data,as:UTF8.self))
    }
    func parser(_ parser:XMLParser, didEndElement elementName:String, namespaceURI:String?, qualifiedName qName:String?) {
        guard !path.isEmpty else { reject(parser); return }
        defer { path.removeLast(); text = "" }
        if kml { endKML(parser); return }
        if (path == ["gpx","rte"] || path == ["gpx","trk","trkseg"]) && segmentPoints < 2 {
            reject(parser)
            return
        }
        guard path.count == 3, path.last == "name", let label else { return }
        if path[1] == "metadata" { name = label }
        if path[1] == "rte" || path[1] == "trk" { routeName = label }
    }
}
