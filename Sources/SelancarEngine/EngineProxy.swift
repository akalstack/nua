import Foundation
import Network
import os

/// The way of a whole profile to the network. What cannot go through it stops.
nonisolated public struct EngineProxy: Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case http, https, socks5 }

    public var kind: Kind
    public var host: String
    public var port: Int
    /// Empty for none. A SOCKS5 proxy with one is not possible, because Chromium cannot sign in there.
    public var name: String
    public var password: Secret

    public init(kind: Kind, host: String, port: Int, name: String = "", password: Secret = Secret("")) {
        (self.kind, self.host, self.port) = (kind, host, port)
        (self.name, self.password) = kind == .socks5 ? ("", Secret("")) : (name, password)
    }

    /// Such as "socks5://proxy.example:1080".
    public var server: String { "\(kind.rawValue)://\(host):\(port)" }

    /// For what macOS loads: pages of its own engine, and what Selancar loads for this profile.
    public var configuration: ProxyConfiguration { configuration(tls: NWProtocolTLS.Options()) }

    /// - Parameter tls: Who vouches for an HTTPS proxy. Only a check brings a certificate that nobody knows.
    public func configuration(tls: NWProtocolTLS.Options) -> ProxyConfiguration {
        let place = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? .any)
        var made =
            switch kind {
            case .http: ProxyConfiguration(httpCONNECTProxy: place)
            case .https: ProxyConfiguration(httpCONNECTProxy: place, tlsOptions: tls)
            case .socks5: ProxyConfiguration(socksv5Proxy: place)
            }
        made.allowFailover = false
        if !name.isEmpty { made.applyCredential(username: name, password: password.value) }
        return made
    }
}

/// Goes along with everything that macOS loads through such a proxy. Without it macOS asks the person by itself for a missing
/// password, and sends them to System Settings, where the proxy of a profile has no place.
nonisolated open class NoProxyQuestions: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let asked = OSAllocatedUnfairLock(initialState: false)
    /// The proxy wanted a name and a password, and there were none.
    public var wasAsked: Bool { asked.withLock { $0 } }

    public func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // The proxy of the whole Mac is in System Settings, and macOS may ask for it.
        guard challenge.protectionSpace.isProxy(), !session.configuration.proxyConfigurations.isEmpty else {
            return completionHandler(.performDefaultHandling, nil)
        }
        asked.withLock { $0 = true }
        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}

/// Who looks up the names of sites.
nonisolated public enum SecureNames: Equatable, Sendable {
    case off
    /// Encrypted when the one of the network can do it.
    case automatic
    /// Always this one, such as "https://dns.example/dns-query".
    case server(String)
}
