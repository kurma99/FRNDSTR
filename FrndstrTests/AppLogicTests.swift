import Foundation
import FrndstrAPI
import Testing
@testable import Frndstr

/// Release safety: the server turns away builds older than `API.minimumAppBuild`, so this build must
/// never be older than that (bump both together, see `API.minimumAppBuild`).
@Suite struct ReleaseTests {
    @Test func thisBuildIsntOlderThanTheMinimumItShipsWith() throws {
        let build = try #require(Int(APIClient.build), "CFBundleVersion isn't a number: \(APIClient.build)")
        #expect(build >= API.minimumAppBuild,
                "Build \(build) would be turned away by a server requiring \(API.minimumAppBuild): bump CURRENT_PROJECT_VERSION.")
    }
}

@MainActor
@Suite struct ServerAddressTests {
    @Test(arguments: [
        ("192.168.1.20:8080", "http://192.168.1.20:8080"),
        ("  nas.tail1234.ts.net:8080/ ", "http://nas.tail1234.ts.net:8080"),
        ("https://photos.example.com/", "https://photos.example.com"),
        ("HTTP://100.71.61.43:8080", "http://100.71.61.43:8080"),
        // Typos and pastes.
        ("http:/frndstr.example.com", "http://frndstr.example.com"),
        ("http//frndstr.example.com", "http://frndstr.example.com"),
        ("https:frndstr.example.com", "https://frndstr.example.com"),
        ("htps://frndstr.example.com", "https://frndstr.example.com"),
        ("hhttp:///frndstr.example.com", "http://frndstr.example.com"),
        ("https:\\\\frndstr.example.com", "https://frndstr.example.com"),
        ("//frndstr.example.com", "http://frndstr.example.com"),
        ("://frndstr.example.com", "http://frndstr.example.com"),
        ("Frndstr.Example.com", "http://frndstr.example.com"),
        ("frndstr. example .com", "http://frndstr.example.com"),
        ("192,168,1,20:8080", "http://192.168.1.20:8080"),
        ("192.168.1.20;8080", "http://192.168.1.20:8080"),
        ("192.168.1.20：8080", "http://192.168.1.20:8080"),
        ("frndstr.example.com:", "http://frndstr.example.com"),
        ("frndstr.example.com.", "http://frndstr.example.com"),
        ("\"frndstr.example.com\"", "http://frndstr.example.com"),
        ("http://192.168.1.20:8080/admin#users", "http://192.168.1.20:8080"),
        ("https://frndstr.example.com/api/health?x=1", "https://frndstr.example.com"),
        ("example.com/frndstr/", "http://example.com/frndstr"),
        ("example.com/frndstr/login", "http://example.com/frndstr"),
        // Hosts that only look like a scheme.
        ("httpbin.org", "http://httpbin.org"),
        ("https.example.com", "http://https.example.com"),
        ("localhost:8090", "http://localhost:8090"),
        ("[::1]:8080", "http://[::1]:8080"),
    ])
    func parsesAddresses(input: String, expected: String) {
        #expect(ServerAddress.parse(input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "   ", "ftp://example.com", "http://", "https:///", ":8080", "//"])
    func rejectsInvalid(input: String) {
        #expect(ServerAddress.parse(input) == nil)
    }

    /// Without a scheme: https first, then http. With one: exactly that.
    @Test func triesHTTPSFirstUnlessTheSchemeIsGiven() {
        #expect(ServerAddress.candidates(for: "frndstr.example.com").map(\.absoluteString)
                == ["https://frndstr.example.com", "http://frndstr.example.com"])
        #expect(ServerAddress.candidates(for: "100.64.0.5:8080").map(\.absoluteString)
                == ["https://100.64.0.5:8080", "http://100.64.0.5:8080"])
        #expect(ServerAddress.candidates(for: "http://100.64.0.5:8080").map(\.absoluteString) == ["http://100.64.0.5:8080"])
        #expect(ServerAddress.candidates(for: "htps:/frndstr.example.com").map(\.absoluteString) == ["https://frndstr.example.com"])
        #expect(ServerAddress.candidates(for: "ftp://x").isEmpty)
    }
}

@MainActor
@Suite struct CustomHeadersTests {
    @Test func cleansAndSends() throws {
        let headers = try #require(CustomHeaders([
            .init(name: " X-Api-Key ", value: " abc123\n"),
            .init(name: "X-Proxy-Token: s3cret", value: ""),   // a whole pasted line
            .init(name: "", value: ""),                          // an empty row is ignored
        ]))
        #expect(headers.fields == ["X-Api-Key": "abc123", "X-Proxy-Token": "s3cret"])
    }

    @Test(arguments: [
        ("X-Api-Key", ""), ("", "value"), ("Bad Name", "x"), ("Ümlaut", "x"),
        ("Authorization", "Basic x"), ("frndstr-build", "1"), ("Host", "x"),
    ])
    func refusesUnusableHeaders(name: String, value: String) {
        #expect(CustomHeaders.problem(name: name, value: value) != nil)
        #expect(CustomHeaders([.init(name: name, value: value)]) == nil)
    }

    @Test func nothingToSendIsNil() {
        #expect(CustomHeaders([]) == nil)
        #expect(CustomHeaders([.init(name: " ", value: "")]) == nil)
    }

    @Test func apiClientSendsThemWithCloudflare() throws {
        let headers = try #require(CustomHeaders([.init(name: "X-Api-Key", value: "abc")]))
        let client = APIClient(baseURL: URL(string: "https://x.example")!,
                               access: CloudflareAccess(clientID: "id", clientSecret: "secret"), customHeaders: headers)
        #expect(client.extraHeaders == ["X-Api-Key": "abc", "CF-Access-Client-Id": "id", "CF-Access-Client-Secret": "secret"])
    }
}

@MainActor
@Suite struct CloudflareAccessTests {
    @Test func trimsAndBuildsHeaders() throws {
        let access = try #require(CloudflareAccess(clientID: " abc.access ", clientSecret: "s3cret\n"))
        #expect(access.headers == ["CF-Access-Client-Id": "abc.access", "CF-Access-Client-Secret": "s3cret"])
    }

    @Test(arguments: [
        ("CF-Access-Client-Id: abc.access", "CF-Access-Client-Secret: s3cret"),
        ("cf-access-client-id:abc.access", "cf-access-client-secret:s3cret"),
        ("\"CF-Access-Client-Id: abc.access\"", " 'CF-Access-Client-Secret: s3cret' \n"),
    ])
    func stripsPastedHeaderNames(id: String, secret: String) throws {
        let access = try #require(CloudflareAccess(clientID: id, clientSecret: secret))
        #expect(access.clientID == "abc.access")
        #expect(access.clientSecret == "s3cret")
    }

    @Test(arguments: [("", "secret"), ("id", "  "), ("", ""), ("CF-Access-Client-Id:", "secret")])
    func needsBothParts(id: String, secret: String) {
        #expect(CloudflareAccess(clientID: id, clientSecret: secret) == nil)
    }
}

