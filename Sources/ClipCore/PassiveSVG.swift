import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A deliberately narrow static SVG subset for standalone image responses.
/// Preserve exact bytes only for geometry with literal styles. Never execute a
/// document, resolve resources, or fall back to a browser for unsupported SVG.
final class PassiveSVG:NSObject, XMLParserDelegate {
    static let limit = 1 << 20
    private var valid = true
    private var depth = 0, shapes = 0, nodes = 0
    private static let shapes:Set<String> = ["rect","circle","ellipse","polygon","polyline","line","path"]
    private static let numbers:Set<String> = ["width","height","x","y","x1","x2","y1","y2","cx","cy","rx","ry","r"]
    private static let presentation:Set<String> = [
        "stroke","stroke-width","stroke-linecap","stroke-linejoin","stroke-miterlimit","stroke-dasharray",
        "fill","fill-rule","opacity","fill-opacity","stroke-opacity","clip-rule"
    ]

    static func accepts(_ data:Data) -> Bool {
        guard data.count <= limit, let text = String(data:data,encoding:.utf8),
              !text.contains("\0"), !text.contains("<!"), !text.contains("&") else { return false }
        // Reject alternate encodings and processing instructions, including stylesheets.
        let content = text.replacing(#/^\s*<\?xml\s+version=["']1\.0["'](?:\s+encoding=["'](?:UTF-8|utf-8)["'])?(?:\s+standalone=["'](?:yes|no)["'])?\s*\?>/#,with:"")
        guard !content.contains("<?"), content.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("<svg") else { return false }
        let gate = PassiveSVG()
        let xml = XMLParser(data:data)
        xml.shouldResolveExternalEntities = false
        xml.delegate = gate
        return xml.parse() && xml.parserError == nil && gate.valid && gate.depth == 0 && gate.shapes > 0
    }

    private static func allowed(_ name:String,_ value:String) -> Bool {
        let v = value.trimmingCharacters(in:.whitespacesAndNewlines)
        if presentation.contains(name) {
            // No CSS functions, escapes, external paint servers or imports.
            return v.wholeMatch(of:#/[a-zA-Z0-9#., %_-]{1,128}/#) != nil
        }
        if numbers.contains(name) {
            let number = v.hasSuffix("px") ? String(v.dropLast(2)) : v
            guard let scalar = Double(number), scalar.isFinite, abs(scalar) <= 32768 else { return false }
            return true
        }
        switch name {
        case "xmlns","xmlns:svg": return v == "http://www.w3.org/2000/svg"
        case "version": return v == "1.1" || v == "1.0"
        case "aria-label","id","role","aria-hidden": return v.count <= 256
        case "viewBox","points": return v.wholeMatch(of:#/[0-9eE,.\s+-]+/#) != nil
        case "d": return v.wholeMatch(of:#/[MmLlHhVvCcSsQqTtAaZz0-9eE,.\s+-]+/#) != nil
        case "transform":
            return v.count <= 512 && v.wholeMatch(of:#/(?:(?:translate|scale|rotate|matrix|skewX|skewY)\([0-9eE,.\s+-]+\)[\s,]*)+/#) != nil
        case "style":
            return v.count <= 1024 && v.split(separator:";").allSatisfy { part in
                let pair = part.split(separator:":",omittingEmptySubsequences:false)
                guard pair.count == 2 else { return false }
                let key = pair[0].trimmingCharacters(in:.whitespacesAndNewlines)
                return presentation.contains(key) && allowed(key,String(pair[1]))
            }
        default: return false
        }
    }

    func parser(_ parser:XMLParser,didStartElement element:String,namespaceURI:String?,
                qualifiedName:String?,attributes fields:[String:String]) {
        nodes += 1
        let shape = Self.shapes.contains(element)
        let allowed = depth == 0 ? element == "svg" && fields["xmlns"] == "http://www.w3.org/2000/svg"
            : shape || ["g","title","desc","defs"].contains(element)
        guard depth < 32, nodes <= 4096, allowed,
              fields.allSatisfy({ Self.allowed($0.key,$0.value) }) else {
            valid = false
            parser.abortParsing()
            return
        }
        if shape { shapes += 1 }
        depth += 1
    }

    func parser(_ parser:XMLParser,didEndElement elementName:String,namespaceURI:String?,qualifiedName:String?) {
        depth -= 1
    }
}

public extension BundleIO {
    /// Recheck before asking the system for an offline thumbnail.
    static func isStaticVector(_ file:URL) -> Bool {
        guard file.isFileURL, file.pathExtension == "svg", let size = try? file.bytes,
              size <= PassiveSVG.limit, let bytes = try? Data(contentsOf:file), bytes.count == size else { return false }
        return PassiveSVG.accepts(bytes)
    }
}
