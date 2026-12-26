import AppKit
import CryptoKit
import Security
import Network
import UniformTypeIdentifiers

extension Data {
    var gmailBase64: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

enum GmailError: Error { case invalid, login, rejected, unknown, storage, browserTimeout, missingSendPermission }

enum GmailMessage {
    static func raw(sender: String, recipient: String, files: [URL]) throws -> String {
        guard KindleReader.accepts(recipient), !recipient.contains(where: { $0.isNewline }),
              sender.range(of: #"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$"#, options: .regularExpression) != nil,
              !sender.contains(where: { $0.isNewline }),
              KindleSelection.plan(for: files).canSend(allowSplit: false), !files.isEmpty else { throw GmailError.invalid }
        let boundary = "drop-" + UUID().uuidString
        var parts = ["From: \(sender)", "To: \(recipient)", "Subject: Drop2Read", "MIME-Version: 1.0",
                     "Content-Type: multipart/mixed; boundary=\"\(boundary)\"", "",
                     "--\(boundary)", "Content-Type: text/plain; charset=UTF-8", "", "Drop2Read"]
        var remaining = KindleSelection.maxMegabytes * 1_000_000
        for file in files {
            let bytes = try Data(contentsOf: file)
            remaining -= bytes.count
            guard remaining >= 0, !bytes.isEmpty else { throw GmailError.invalid }
            let name = file.lastPathComponent.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._"))!
            let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            parts += ["--\(boundary)", "Content-Type: \(type)",
                      "Content-Disposition: attachment; filename*=UTF-8''\(name)",
                      "Content-Transfer-Encoding: base64", "",
                      bytes.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])]
        }
        parts += ["--\(boundary)--", ""]
        return Data(parts.joined(separator: "\r\n").utf8).gmailBase64
    }
}

struct GmailClient {
    struct Config: Decodable {
        let client_id: String
        let client_secret: String
    }
    struct File: Decodable { let installed: Config }
    let config: Config
    let session: URLSession
    static var installed: GmailClient? {
        guard let url = Bundle.main.url(forResource: "GoogleDesktop", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return GmailClient(config: file.installed, session: URLSession(configuration: .ephemeral))
    }
    static func form(_ fields: [String:String]) -> String {
        var c = URLComponents()
        c.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        return (c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
    }
    func token(_ fields: [String:String]) async throws -> [String:Any] {
        var request = URLRequest(url: URL(string:"https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField:"Content-Type")
        request.httpBody = Data(Self.form(fields.merging(["client_id":config.client_id,"client_secret":config.client_secret]) { _,new in new }).utf8)
        return try await json(request)
    }
    func json(_ request: URLRequest) async throws -> [String:Any] {
        let (data,response) = try await session.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let value = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw GmailError.login }
        return value
    }
    func identity(_ access: String) async throws -> String {
        var r = URLRequest(url: URL(string:"https://openidconnect.googleapis.com/v1/userinfo")!)
        r.setValue("Bearer " + access,forHTTPHeaderField:"Authorization")
        let user = try await json(r)
        guard let email = user["email"] as? String, user["email_verified"] as? Bool == true else { throw GmailError.login }
        return email.lowercased()
    }
    func access(for address: String) async throws -> String {
        let refresh = try GmailKey.read(address)
        let result = try await token(["grant_type":"refresh_token","refresh_token":refresh])
        guard let access = result["access_token"] as? String,
              try await identity(access) == address.lowercased() else { throw GmailError.login }
        return access
    }
    func send(raw: String, access: String) async throws {
        var r = URLRequest(url: URL(string:"https://gmail.googleapis.com/gmail/v1/users/me/messages/send")!)
        r.httpMethod = "POST"
        r.setValue("Bearer " + access,forHTTPHeaderField:"Authorization")
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.httpBody = try JSONEncoder().encode(["raw":raw])
        let (data,response) = try await session.data(for:r)
        try Self.validate(data,response)
    }
    static func validate(_ data:Data, _ response:URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw GmailError.unknown }
        if (400...499).contains(http.statusCode) { throw GmailError.rejected }
        guard http.statusCode == 200, let reply = try? JSONDecoder().decode(Receipt.self,from:data),
              !reply.id.isEmpty else { throw GmailError.unknown }
    }
    struct Receipt: Decodable { let id: String }
}

enum GmailKey {
    static func query(_ address:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"local.sendtokindle.gmail",
         kSecAttrAccount as String:address.lowercased()]
    }
    static func read(_ address:String) throws -> String {
        var q = query(address)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item) == errSecSuccess,
              let data = item as? Data, let value = String(data:data,encoding:.utf8) else { throw GmailError.login }
        return value
    }
    static func save(_ value:String, for address:String) throws {
        var q = query(address)
        let fields = [kSecValueData as String:Data(value.utf8)]
        let result = SecItemUpdate(q as CFDictionary,fields as CFDictionary)
        if result == errSecSuccess { return }
        guard result == errSecItemNotFound else { throw GmailError.storage }
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        q[kSecValueData as String] = Data(value.utf8)
        guard SecItemAdd(q as CFDictionary,nil) == errSecSuccess else { throw GmailError.storage }
    }
}

@MainActor
final class GoogleLogin {
    private var pending: CheckedContinuation<String,Error>?
    private var listener: NWListener?
    private var redirect = ""
    private let state = UUID().uuidString
    private let verifier = Data((0..<48).map { _ in UInt8.random(in: 0...255) }).gmailBase64

    // Google has redirected the browser, but token exchange and scope checks are still pending.
    static func returnPage(language: AppLanguage, resources: URL?) -> Data {
        func image(_ file: String, _ mime: String, _ style: String) -> String {
            guard let url = resources?.appendingPathComponent(file),
                  let data = try? Data(contentsOf:url) else { return "" }
            return #"<img class="\#(style)" alt="" src="data:\#(mime);base64,\#(data.base64EncodedString())">"#
        }
        let title = language.text("Вернись в Drop2Read", "Return to Drop2Read")
        let close = language.text("Эту вкладку можно закрыть.", "You can close this tab.")
        let result = language.text("Результат подключения появится в приложении.", "Check the app to see if Gmail connected.")
        let body = """
        <!doctype html>
        <html lang="\(language.rawValue)"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title)</title><link rel="icon" href="data:,">
        <style>
        body{margin:0;min-height:100vh;min-height:100dvh;display:grid;grid-template-rows:1fr auto 1fr;
          text-align:center;color:#223a2a;background:linear-gradient(#fcfaf0,#e8f0d9);
          font:clamp(16px,2.1vw,20px)/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
        main{grid-row:2;padding:20px}
        .mark{display:grid;place-items:center;position:relative;width:82px;height:82px;margin:auto}
        .icon{width:100%}
        .mark:before,.mark:after{content:"✦";position:absolute;color:#abbc98}
        .mark:before{left:-36px;font-size:26px}
        .mark:after{right:-42px;top:-8px;font-size:42px}
        h1{font:bold clamp(25px,4.6vw,48px)/1.2 Georgia,serif;margin:22px 0}
        p{margin:0;text-wrap:balance}
        footer{grid-row:3;position:relative}
        .hills{position:absolute;bottom:0;left:0;width:100%;height:100%;max-height:min(30vh,24vw);object-fit:fill}
        </style></head>
        <body><main><div class="mark" aria-hidden="true">\(image("icon.png","image/png","icon"))</div>
        <h1>\(title)</h1><p>\(close)</p><p>\(result)</p></main>
        <footer aria-hidden="true">\(image("hills.svg","image/svg+xml","hills"))</footer></body></html>
        """
        let headers = ["HTTP/1.1 200 OK", "Content-Type: text/html; charset=utf-8",
                       "Cache-Control: no-store", "Referrer-Policy: no-referrer",
                       "Content-Security-Policy: default-src 'none'; img-src data:; style-src 'unsafe-inline'; frame-ancestors 'none'",
                       "Content-Length: \(body.utf8.count)", "Connection: close"]
        return Data((headers.joined(separator:"\r\n") + "\r\n\r\n" + body).utf8)
    }

    static func callback(_ target: String, state: String) throws -> String {
        guard let c = URLComponents(string:target), c.path == "/", c.host == nil,
              let items = c.queryItems, items.filter({$0.name == "state"}).count == 1,
              items.first(where: {$0.name == "state"})?.value == state,
              let code = items.first(where: {$0.name == "code"})?.value, !code.isEmpty else { throw GmailError.login }
        return code
    }
    func connect(_ client: GmailClient) async throws -> String {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
        let server = try NWListener(using:parameters)
        listener = server
        server.stateUpdateHandler = { [weak self] status in
            Task { @MainActor in
                guard let self, self.pending != nil else { return }
                switch status {
                case .ready:
                    guard let port = self.listener?.port else { self.cancel(); return }
                    self.redirect = "http://127.0.0.1:\(port.rawValue)/"
                    let fields = ["client_id":client.config.client_id,"redirect_uri":self.redirect,"response_type":"code",
                                  "scope":"openid email https://www.googleapis.com/auth/gmail.send",
                                  "state":self.state,"access_type":"offline","prompt":"select_account consent",
                                  "code_challenge_method":"S256","code_challenge":Data(SHA256.hash(data:Data(self.verifier.utf8))).gmailBase64]
                    guard let url = URL(string:"https://accounts.google.com/o/oauth2/v2/auth?" + GmailClient.form(fields)),
                          NSWorkspace.shared.open(url) else { self.cancel(); return }
                case .failed: self.cancel()
                default: break
                }
            }
        }
        server.newConnectionHandler = { [weak self] connection in
            connection.start(queue:.main)
            connection.receive(minimumIncompleteLength:1,maximumLength:16384) { [weak self] data,_,_,_ in
                Task { @MainActor in
                    guard let self, let data, let line = String(data:data,encoding:.utf8)?.components(separatedBy:"\r\n").first,
                          line.hasPrefix("GET /?"), let target = line.split(separator:" ").dropFirst().first,
                          self.pending != nil else { connection.cancel(); return }
                    let result = Result { try Self.callback(String(target),state:self.state) }
                    let message = Self.returnPage(language:AppLanguage.current, resources:Bundle.main.resourceURL)
                    connection.send(content:message,completion:.contentProcessed { _ in connection.cancel() })
                    self.pending?.resume(with:result)
                    self.pending = nil
                    self.listener?.cancel()
                }
            }
        }
        let code = try await waitForCode { server.start(queue: .main) }
        let response = try await client.token(["code":code,"code_verifier":verifier,"redirect_uri":redirect,"grant_type":"authorization_code"])
        try Self.requireSendPermission(response["scope"] as? String)
        guard let access = response["access_token"] as? String,
              let refresh = response["refresh_token"] as? String else { throw GmailError.login }
        let address = try await client.identity(access)
        try Task.checkCancellation()
        try GmailKey.save(refresh,for:address)
        return address
    }
    nonisolated static func requireSendPermission(_ scope: String?) throws {
        guard let scope, !scope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw GmailError.login }
        guard scope.split(separator: " ").contains("https://www.googleapis.com/auth/gmail.send") else {
            throw GmailError.missingSendPermission
        }
    }

    nonisolated static let browserTimeout: Duration = .seconds(300)

    func waitForCode(timeout: Duration = GoogleLogin.browserTimeout, start: () -> Void) async throws -> String {
        let timer = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard let self, self.pending != nil else { return }
            self.cancel(reason: .browserTimeout)
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            start()
        }
    }

    func cancel(reason: GmailError = .login) {
        pending?.resume(throwing:reason)
        pending = nil
        listener?.cancel()
    }
}

enum SenderProvider: String {
    case gmail, mail

    var name: String { self == .gmail ? "Gmail" : localized("Почта", "Mail") }
    var icon: NSImage? {
        self == .gmail ? Bundle.main.url(forResource:"Google",withExtension:"png").flatMap { NSImage(contentsOf:$0) } :
            NSWorkspace.shared.icon(forFile:"/System/Applications/Mail.app")
    }

    static func selected(for address:String, in defaults:UserDefaults = .standard) -> SenderProvider {
        if let choice = defaults.dictionary(forKey:"SenderChoice") as? [String:String],
           choice["address"]?.caseInsensitiveCompare(address) == .orderedSame,
           let value = choice["provider"], let provider = SenderProvider(rawValue:value) {
            return provider
        }
        // Older builds stored only an address and preferred Gmail for duplicates.
        let connected = defaults.stringArray(forKey:"GoogleSenders") ?? []
        return connected.contains { $0.caseInsensitiveCompare(address) == .orderedSame } ? .gmail : .mail
    }

    func save(for address:String, in defaults:UserDefaults = .standard) {
        defaults.set(["address":address,"provider":rawValue],forKey:"SenderChoice")
    }
}

enum GmailAccounts {
    static func merged(_ google:[String], _ mail:[String]) -> [String] {
        var seen = Set<String>()
        return (google + mail).filter { seen.insert($0.lowercased()).inserted }
    }
    static var connected: [String] {
        get { UserDefaults.standard.stringArray(forKey:"GoogleSenders") ?? [] }
        set { UserDefaults.standard.set(newValue,forKey:"GoogleSenders") }
    }

}

@MainActor
enum GmailStartSound {
    static let key = "PlayGmailStartSound"
    private static let sound = Bundle.main.url(forResource: "SendStart", withExtension: "wav")
        .flatMap { NSSound(contentsOf: $0, byReference: false) }

    static func begin(enabled: Bool, play: () -> Void) {
        if enabled { play() }
    }

    static func play() {
        sound?.stop()
        sound?.play()
    }
}
