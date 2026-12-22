import Foundation
import Network
import Testing
@testable import DynamicNotch

/// El servidor local (127.0.0.1:48123) sólo atiende programas de esta Mac, nunca páginas web
@Suite struct LocalServerTests {
    @Test func acceptsCurlAndScripts() {
        #expect(AgentIPCService.isTrustedLocalClient(headerLines: ["Host: 127.0.0.1:48123", "User-Agent: curl/8.7.1", "Accept: */*"]))
        #expect(AgentIPCService.isTrustedLocalClient(headerLines: ["Host: localhost:48123", "Content-Type: application/json"]))
    }

    @Test func rejectsBrowsers() {
        #expect(!AgentIPCService.isTrustedLocalClient(headerLines: ["Host: 127.0.0.1:48123", "Origin: https://example.com"]))
        #expect(!AgentIPCService.isTrustedLocalClient(headerLines: ["Host: 127.0.0.1:48123", "Sec-Fetch-Site: cross-site"]))
        #expect(!AgentIPCService.isTrustedLocalClient(headerLines: ["Host: 127.0.0.1:48123", "origin: null"]))
    }

    @Test func onlyLoopbackAddresses() throws {
        #expect(AgentIPCService.isLoopback(.ipv4(.loopback)))
        #expect(AgentIPCService.isLoopback(.ipv6(.loopback)))
        #expect(AgentIPCService.isLoopback(.ipv6(try #require(IPv6Address("::ffff:127.0.0.1")))))
        // Contienen "::1" como texto, pero son de otro equipo
        for other in ["fe80::1", "fe80::1234:5678:9abc:def0", "2001:db8::1"] {
            #expect(!AgentIPCService.isLoopback(.ipv6(try #require(IPv6Address(other)))))
        }
        #expect(!AgentIPCService.isLoopback(.ipv4(try #require(IPv4Address("192.168.100.7")))))
    }

    @Test func rejectsOtherHosts() {
        // DNS rebinding: un dominio que apunta a 127.0.0.1
        #expect(!AgentIPCService.isTrustedLocalClient(headerLines: ["Host: malo.example.com:48123"]))
    }
}
