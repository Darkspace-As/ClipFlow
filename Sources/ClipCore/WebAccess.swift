import Foundation
import CoreFoundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

enum WebAccess {
    // Block literal IP addresses at URL validation. Also check every address
    // returned for the hostname before starting or following a request.
    static func routable(_ bytes:[UInt8]) -> Bool {
        if bytes.count == 4 {
            let a = bytes[0], b = bytes[1]
            if [0,10,127].contains(a) || a >= 224 { return false }
            if a == 100 && (64...127).contains(b) { return false }
            if a == 169 && b == 254 || a == 172 && (16...31).contains(b) { return false }
            if a == 192 && (b == 168 || b == 0 || b == 88) { return false }
            if a == 198 && b == 51 && bytes[2] == 100 || a == 203 && b == 0 && bytes[2] == 113 { return false }
            return true
        }
        guard bytes.count == 16 else { return false }
        if bytes.prefix(12).elementsEqual([0,0,0,0,0,0,0,0,0,0,255,255]) ||
           bytes.prefix(12).elementsEqual([0,100,255,155,0,0,0,0,0,0,0,0]) {
            return routable(Array(bytes.suffix(4)))
        }
        return bytes[0] & 0xe0 == 0x20 && !bytes.starts(with:[32,2]) &&
               !bytes.starts(with:[32,1,13,184]) && !bytes.starts(with:[32,1,0,0])
    }

    private static func resolve(_ host:String) -> Bool {
        var result:UnsafeMutablePointer<addrinfo>?
        var hints = addrinfo()
        hints.ai_flags = AI_ADDRCONFIG
        guard getaddrinfo(host,nil,&hints,&result) == 0, let first = result else { return false }
        defer { freeaddrinfo(first) }
        var cursor = result
        while let node = cursor {
            defer { cursor = node.pointee.ai_next }
            guard let addr = node.pointee.ai_addr else { return false }
            let bytes:[UInt8]
            switch node.pointee.ai_family {
            case AF_INET:
                var value = addr.withMemoryRebound(to:sockaddr_in.self,capacity:1) { $0.pointee.sin_addr }
                bytes = withUnsafeBytes(of:&value) { Array($0) }
            case AF_INET6:
                var value = addr.withMemoryRebound(to:sockaddr_in6.self,capacity:1) { $0.pointee.sin6_addr }
                bytes = withUnsafeBytes(of:&value) { Array($0) }
            default: return false
            }
            guard routable(bytes) else { return false }
        }
        return true
    }

    static func publicHost(_ url:URL) async -> Bool {
        guard PublicWeb.allowed(url), let host = url.host else { return false }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos:.utility).async {
                continuation.resume(returning:resolve(host))
            }
        }
    }

    static func decode(_ data:Data) -> String? {
        if let text = String(data:data,encoding:.utf8) { return text }
        let header = String(decoding:data.prefix(8192),as:UTF8.self).lowercased()
        if header.firstMatch(of:#/charset\s*=\s*["']?(?:gbk|gb2312|gb18030)\b/#) != nil {
            let encoding = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            return data.withUnsafeBytes { raw -> String? in
                guard let address = raw.bindMemory(to:UInt8.self).baseAddress,
                      let decoded = CFStringCreateWithBytes(nil,address,raw.count,encoding,false) else { return nil }
                var characters = [UInt16](repeating:0,count:CFStringGetLength(decoded))
                CFStringGetCharacters(decoded,CFRange(location:0,length:characters.count),&characters)
                return String(decoding:characters,as:UTF16.self)
            }
        }
        return String(data:data,encoding:.isoLatin1)
    }
}
