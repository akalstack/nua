import Foundation

/// Addresses of this Mac and of the network it is in. Routers, printers and servers at home trust whoever reaches them, so
/// a program that only wants to read the web has to ask for them.
public enum LocalAddress {
    public static func isLocal(host: String) -> Bool {
        let name = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[].")).split(separator: "%").first ?? ""
        let ends = ["localhost", "local", "internal", "lan", "home", "intranet"]
        return !name.contains(".") && !name.contains(":") || ends.contains { name == $0 || name.hasSuffix("." + $0) }
            || name.hasSuffix(".home.arpa")
    }

    /// - Parameter address: As the network says it, 4 bytes or 16.
    public static func isLocal(_ address: [UInt8]) -> Bool {
        if address.count == 4 {
            switch (address[0], address[1]) {
            case (0, _), (10, _), (127, _), (169, 254), (192, 168), (172, 16...31), (100, 64...127), (198, 18...19): return true
            case (224...255, _): return true
            default: return false
            }
        }
        guard address.count == 16 else { return true }
        if address[0..<10].allSatisfy({ $0 == 0 }), address[10] == 0xff, address[11] == 0xff {
            return isLocal(Array(address[12...]))
        }
        // The two ways to write an old address into a new one.
        if Array(address[0..<12]) == [0, 0x64, 0xff, 0x9b, 0, 0, 0, 0, 0, 0, 0, 0] { return isLocal(Array(address[12...])) }
        if address[0..<15].allSatisfy({ $0 == 0 }) { return true }
        return address[0] & 0xfe == 0xfc || address[0] == 0xfe && address[1] & 0x80 == 0x80 || address[0] == 0xff
    }
}
