import Combine
import SwiftUI
import WebKit

@MainActor
final class AppModel: NSObject, ObservableObject {
    @Published var portal = ""
    @Published var samlUsername = ""
    @Published var capturedSAMLUsername = ""
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var prelogin = PreloginResponse.empty
    @Published var decodedSAMLURLText = ""
    @Published var navigationLog: [String] = []
    @Published var artifactGroups: [ArtifactGroup] = []
    @Published var selectedArtifact: ArtifactRecord?
    @Published var shouldOpenSAMLWindow = false

    let webView: WKWebView
    private let session: URLSession
    private var samlCompleted = false
    private var capturedServerHost: String?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        session = URLSession(configuration: .ephemeral)
        super.init()
        webView.navigationDelegate = self
    }

    var normalizedPortal: String {
        portal.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var portalHostPort: String {
        if let server = capturedServerHost {
            return server
        }

        guard let components = normalizedPortalComponents, let host = components.host else {
            return normalizedPortal
        }

        if let port = components.port {
            return "\(host):\(port)"
        }

        return host
    }

    private func hostAndPort(from host: String) -> String {
        if host.contains(":") { return host }
        if let components = normalizedPortalComponents, let port = components.port, port != 443 {
            return "\(host):\(port)"
        }
        return host
    }

    var samlFlowComplete: Bool {
        !capturedSAMLUsername.isEmpty && (preferredPreloginCookie != nil || preferredPortalUserauthCookie != nil)
    }

    var commandWarning: String {
        if samlUsername.isEmpty {
            return "OpenConnect usually needs the SAML username. Capture `saml-username` or enter your corporate email manually."
        }

        if !samlFlowComplete {
            return "SAML flow incomplete. Need both `saml-username` AND (`prelogin-cookie` OR `portal-userauthcookie`)."
        }

        guard let selectedArtifact else {
            return "Select `prelogin-cookie` or `portal-userauthcookie` before testing with OpenConnect."
        }

        if selectedArtifact.normalizedName == "unknown-token" {
            return "Unknown token cannot be used for recommended OpenConnect commands because the app could not prove it was `prelogin-cookie` or `portal-userauthcookie`."
        }

        if !selectedArtifact.isPreferredOpenConnectArtifact {
            return "Selected artifact is not `prelogin-cookie` or `portal-userauthcookie`."
        }

        return ""
    }

    var preferredPortalUserauthCookie: ArtifactRecord? {
        artifactGroups.flatMap(\ .artifacts).first { $0.normalizedName == "portal-userauthcookie" }
    }

    var preferredPreloginCookie: ArtifactRecord? {
        artifactGroups.flatMap(\ .artifacts).first { $0.normalizedName == "prelogin-cookie" }
    }

    func generatedCommand(for kind: OpenConnectCommandKind) -> String {
        let artifact = artifactForCommand(kind)
        let tokenValue = artifact?.value ?? "<TOKEN>"
        let tokenName = artifact?.name ?? defaultTokenName(for: kind)

        let input = OpenConnectCommandInput(
            portal: portalHostPort,
            samlUsername: samlUsername,
            tokenValue: tokenValue,
            tokenName: tokenName,
            verbose: true
        )

        if kind != .legacyCookieOnStdin, artifact?.isPreferredOpenConnectArtifact != true {
            return "# Recommended command unavailable\n# Capture exact `prelogin-cookie` or `portal-userauthcookie` first."
        }

        return OpenConnectCommandBuilder.build(input: input, kind: kind)
    }

    func runPrelogin() async {
        errorMessage = nil
        prelogin = .empty
        decodedSAMLURLText = ""
        selectedArtifact = nil
        capturedSAMLUsername = ""
        artifactGroups = []
        samlCompleted = false
        capturedServerHost = nil
        shouldOpenSAMLWindow = false
        isLoading = true

        defer {
            isLoading = false
        }

        do {
            let xmlString = try await fetchPreloginXML()
            let parsed = try PreloginXMLParser.parse(xml: xmlString)
            prelogin = parsed
            decodedSAMLURLText = parsed.decodedSAMLURL?.absoluteString ?? ""
            updateSAMLUsernameIfNeeded(parsed.samlUsername)
            addPreloginArtifacts(from: parsed)

            guard let samlURL = parsed.decodedSAMLURL else {
                throw AppError.invalidSAMLRequest
            }

            log("Prelogin success: status=\(parsed.status.ifEmpty("unknown")) portal=\(normalizedPortal)")
            loadSAMLURL(samlURL)
        } catch {
            errorMessage = error.localizedDescription
            log("Prelogin failed: \(error.localizedDescription)")
        }
    }

    func selectArtifact(_ artifact: ArtifactRecord) {
        selectedArtifact = artifact
        if artifact.normalizedName == "saml-username" {
            updateSAMLUsernameIfNeeded(artifact.value)
        }
    }

    func apply(account: SavedAccount) {
        portal = account.portal
        samlUsername = account.email
    }

    func copyText(_ value: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
    }

    private func fetchPreloginXML() async throws -> String {
        let paths = ["/ssl-vpn/prelogin.esp", "/global-protect/prelogin.esp"]
        var lastError: Error?

        for path in paths {
            do {
                let request = try buildPreloginRequest(path: path)
                log("Prelogin request: \(redact(request.url))")
                let (data, response) = try await session.data(for: request)

                guard let httpResponse = response as? HTTPURLResponse else {
                    throw AppError.invalidResponse
                }

                captureArtifacts(fromHeaders: httpResponse.allHeaderFields, sourceURL: finalURLString(for: request.url), isAfterSAML: samlCompleted)

                guard (200 ..< 300).contains(httpResponse.statusCode) else {
                    throw AppError.httpStatus(httpResponse.statusCode)
                }

                guard let xml = String(data: data, encoding: .utf8) else {
                    throw AppError.invalidXMLData
                }

                captureArtifacts(fromBody: xml, sourceURL: finalURLString(for: request.url), source: .xmlBody, isAfterSAML: samlCompleted)
                return xml
            } catch {
                lastError = error
            }
        }

        throw lastError ?? AppError.preloginFailed
    }

    private func buildPreloginRequest(path: String) throws -> URLRequest {
        let url = try buildPortalURL(path: path)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "tmp", value: "tmp"),
            URLQueryItem(name: "kerberos-support", value: "yes"),
            URLQueryItem(name: "ipv6-support", value: "yes"),
            URLQueryItem(name: "clientVer", value: "4100"),
            URLQueryItem(name: "clientos", value: "Mac")
        ]

        guard let finalURL = components?.url else {
            throw AppError.invalidPortal
        }

        var request = URLRequest(url: finalURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("PAN GlobalProtect", forHTTPHeaderField: "User-Agent")
        request.httpBody = Data()
        return request
    }

    private func buildPortalURL(path: String) throws -> URL {
        guard !normalizedPortal.isEmpty else {
            throw AppError.emptyPortal
        }

        guard var components = normalizedPortalComponents else {
            throw AppError.invalidPortal
        }

        components.path = path

        guard let url = components.url else {
            throw AppError.invalidPortal
        }

        return url
    }

    private var normalizedPortalComponents: URLComponents? {
        let value = normalizedPortal
        guard !value.isEmpty else { return nil }

        if value.contains("://") {
            guard var components = URLComponents(string: value), components.host != nil else {
                return nil
            }

            if components.scheme == nil {
                components.scheme = "https"
            }

            return components
        }

        guard let components = URLComponents(string: "https://\(value)"), components.host != nil else {
            return nil
        }

        return components
    }

    private func loadSAMLURL(_ url: URL) {
        captureArtifacts(fromURL: url, isAfterSAML: samlCompleted)
        webView.customUserAgent = "PAN GlobalProtect"
        webView.load(URLRequest(url: url))
        shouldOpenSAMLWindow = true
    }

    private func captureAllCookieLike(from html: String, sourceURL: String) {
        for name in ArtifactName.cookieFieldNames {
            let escaped = NSRegularExpression.escapedPattern(for: name)
            let patterns = [
                "\(escaped)\\s*[:=]\\s*'([^']+)'",
                "\(escaped)\\s*[:=]\\s*\"([^\"]+)\"",
                "<\(escaped)>([^<]+)</\(escaped)>",
                "name=[\"']\(escaped)[\"'][^>]*value=[\"']([^\"']+)[\"']",
            ]

            for pattern in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { continue }
                let range = NSRange(html.startIndex..<html.endIndex, in: html)
                let matches = regex.matches(in: html, options: [], range: range)

                for match in matches {
                    guard match.numberOfRanges > 1, let captureRange = Range(match.range(at: 1), in: html) else { continue }
                    let value = String(html[captureRange]).trimmed
                    guard !value.isEmpty, value.count > 5 else { continue }
                    addArtifact(name: name, value: value, domain: portalHostPort, source: .htmlBody, sourceURL: sourceURL, isAfterSAML: samlCompleted)
                    if name == "saml-username" { updateSAMLUsernameIfNeeded(value) }
                }
            }
        }
    }

    private func log(_ message: String) {
        navigationLog.append(message)
    }

    private func logArtifact(_ artifact: ArtifactRecord) {
        let relativePhase = artifact.isAfterSAMLCompletion ? "after SAML" : "before SAML"
        log("Artifact captured: name=\(artifact.name) source=\(artifact.source.rawValue) url=\(artifact.sourceURL) timestamp=\(artifact.capturedAt.formatted(date: .omitted, time: .standard)) phase=\(relativePhase)")
    }

    private func updateSAMLUsernameIfNeeded(_ value: String?) {
        guard let value, !value.trimmed.isEmpty else { return }
        capturedSAMLUsername = value.trimmed
        if samlUsername.isEmpty {
            samlUsername = value.trimmed
        }
    }

    private func addPreloginArtifacts(from response: PreloginResponse) {
        if !response.samlUsername.isEmpty {
            addArtifact(name: "saml-username", value: response.samlUsername, domain: portalHostPort, source: .xmlBody, sourceURL: portalHostPort, isAfterSAML: false)
        }

        if !response.samlAuthStatus.isEmpty {
            addArtifact(name: "saml-auth-status", value: response.samlAuthStatus, domain: portalHostPort, source: .xmlBody, sourceURL: portalHostPort, isAfterSAML: false)
        }

        if !response.samlSLO.isEmpty {
            addArtifact(name: "saml-slo", value: response.samlSLO, domain: portalHostPort, source: .xmlBody, sourceURL: portalHostPort, isAfterSAML: false)
        }
    }

    private func sanitizeHeaders(_ headers: [AnyHashable: Any]) -> String {
        let sensitiveHeaderKeys = Set([
            "authorization", "cookie", "set-cookie", "prelogin-cookie", "portal-userauthcookie",
            "x-saml", "x-auth", "sessid", "saml-username"
        ])

        return headers.compactMap { (key, value) -> String? in
            guard let name = key as? String else { return nil }
            let sanitizedValue = sensitiveHeaderKeys.contains(name.lowercased()) ? "<redacted>" : String(describing: value)
            return "\(name): \(sanitizedValue)"
        }.sorted().joined(separator: "; ")
    }

    private func captureArtifacts(fromCookieHeader setCookie: String, sourceURL: String, isAfterSAML: Bool) {
        let exactNames = ArtifactName.exactNames
        let pairs = setCookie.components(separatedBy: ";")

        for pair in pairs {
            let trimmed = pair.trimmingCharacters(in: .whitespaces)
            guard let separatorIndex = trimmed.firstIndex(of: "=") else { continue }
            let name = String(trimmed[..<separatorIndex]).lowercased()
            guard exactNames.contains(name) else { continue }
            let value = String(trimmed[trimmed.index(after: separatorIndex)...])
            addArtifact(name: name, value: value, domain: portalHostPort, source: .responseHeader, sourceURL: sourceURL, isAfterSAML: isAfterSAML)
            if name == "saml-username" { updateSAMLUsernameIfNeeded(value) }
        }
    }

    private func captureArtifacts(fromHeaders headers: [AnyHashable: Any], sourceURL: String, isAfterSAML: Bool) {
        let cookieFieldNames = ["prelogin-cookie", "portal-userauthcookie"]

        for (key, value) in headers {
            guard let name = key as? String else { continue }
            let lowercasedName = name.lowercased()
            let stringValue = String(describing: value)

            if lowercasedName.hasPrefix("saml-") || cookieFieldNames.contains(lowercasedName) {
                addArtifact(name: lowercasedName, value: stringValue, domain: portalHostPort, source: .responseHeader, sourceURL: sourceURL, isAfterSAML: isAfterSAML)
                if lowercasedName == "saml-username" {
                    updateSAMLUsernameIfNeeded(stringValue)
                }
            }
        }
    }

    private func captureArtifacts(fromURL url: URL, isAfterSAML: Bool) {
        let sourceURL = finalURLString(for: url)
        let exactNames = ArtifactName.exactNames

        for name in exactNames {
            if let value = url.queryValue(for: name) {
                addArtifact(name: name, value: value, domain: url.host ?? portalHostPort, source: .urlQuery, sourceURL: sourceURL, isAfterSAML: isAfterSAML)
                if name == "saml-username" {
                    updateSAMLUsernameIfNeeded(value)
                }
            }
        }
    }

    private func captureArtifacts(fromBody body: String, sourceURL: String, source: ArtifactSource, isAfterSAML: Bool) {
        for name in ArtifactName.exactNames {
            if let xmlValue = extractXMLValue(named: name, from: body) {
                addArtifact(name: name, value: xmlValue, domain: portalHostPort, source: source, sourceURL: sourceURL, isAfterSAML: isAfterSAML)
                if name == "saml-username" { updateSAMLUsernameIfNeeded(xmlValue) }
            }

            if let hiddenValue = extractHiddenInputValue(named: name, from: body) {
                addArtifact(name: name, value: hiddenValue, domain: portalHostPort, source: .hiddenInput, sourceURL: sourceURL, isAfterSAML: isAfterSAML)
                if name == "saml-username" { updateSAMLUsernameIfNeeded(hiddenValue) }
            }
        }

        extractArtifactsFromComments(in: body, sourceURL: sourceURL, source: source, isAfterSAML: isAfterSAML)

        if let unknownToken = extractUnknownToken(from: body) {
            addArtifact(name: "unknown-token", value: unknownToken, domain: portalHostPort, source: source, sourceURL: sourceURL, isAfterSAML: isAfterSAML)
        }
    }

    private func addArtifact(name: String, value: String, domain: String, source: ArtifactSource, sourceURL: String, isAfterSAML: Bool) {
        let trimmedValue = value.trimmed
        guard !trimmedValue.isEmpty else { return }

        let artifact = ArtifactRecord(
            name: name,
            value: trimmedValue,
            domain: domain,
            source: source,
            sourceURL: sourceURL,
            capturedAt: Date(),
            isAfterSAMLCompletion: isAfterSAML
        )

        var allArtifacts = artifactGroups.flatMap(\ .artifacts)
        guard !allArtifacts.contains(artifact) else { return }
        allArtifacts.append(artifact)
        artifactGroups = ArtifactGroup.makeGroups(from: allArtifacts)
        logArtifact(artifact)

        if selectedArtifact == nil || artifact.isTokenCandidate {
            selectedArtifact = artifact
        }
    }

    private func extractXMLValue(named name: String, from body: String) -> String? {
        let pattern = "<\(NSRegularExpression.escapedPattern(for: name))>(.*?)</\(NSRegularExpression.escapedPattern(for: name))>"
        return firstMatch(for: pattern, in: body)
    }

    private func extractHiddenInputValue(named name: String, from body: String) -> String? {
        let pattern = "name=['\"]\(NSRegularExpression.escapedPattern(for: name))['\"][^>]*value=['\"]([^'\"]+)['\"]"
        return firstMatch(for: pattern, in: body)
    }

    private func extractArtifactsFromComments(in body: String, sourceURL: String, source: ArtifactSource, isAfterSAML: Bool) {
        let commentPattern = "<!--(.*?)-->"
        guard let regex = try? NSRegularExpression(pattern: commentPattern, options: [.dotMatchesLineSeparators]) else { return }

        let range = NSRange(body.startIndex..<body.endIndex, in: body)
        let matches = regex.matches(in: body, options: [], range: range)

        for match in matches {
            guard match.numberOfRanges > 1, let captureRange = Range(match.range(at: 1), in: body) else { continue }
            let commentText = String(body[captureRange]).trimmingCharacters(in: .whitespacesAndNewlines)

            let wrapped = "<fakexmlroot>\(commentText)</fakexmlroot>"
            guard let data = wrapped.data(using: .utf8) else { continue }

            let parser = XMLParser(data: data)
            let delegate = CommentXMLDelegate()
            parser.delegate = delegate

            if parser.parse() {
                for (tag, text) in delegate.foundTags {
                    let trimmed = text.trimmed
                    guard !trimmed.isEmpty else { continue }
                    addArtifact(name: tag, value: trimmed, domain: portalHostPort, source: source, sourceURL: sourceURL, isAfterSAML: isAfterSAML)
                    if tag == "saml-username" { updateSAMLUsernameIfNeeded(trimmed) }
                }
            }
        }
    }

    private func extractUnknownToken(from body: String) -> String? {
        let pattern = "\\b[0-9A-Za-z_-]{20,}\\.[0-9A-Za-z._-]{10,}\\b"
        return firstMatch(for: pattern, in: body)
    }

    private func firstMatch(for pattern: String, in body: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }

        let range = NSRange(body.startIndex..<body.endIndex, in: body)
        guard let match = regex.firstMatch(in: body, options: [], range: range), match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: body) else {
            return nil
        }

        return String(body[captureRange])
    }

    fileprivate func syncArtifacts() {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            Task { @MainActor in
                guard let self else { return }

                for cookie in cookies {
                    let lowercasedName = cookie.name.lowercased()
                    if ArtifactName.exactNames.contains(lowercasedName) {
                        self.addArtifact(
                            name: lowercasedName,
                            value: cookie.value,
                            domain: cookie.domain,
                            source: .cookieStore,
                            sourceURL: self.finalURLString(for: self.webView.url),
                            isAfterSAML: self.samlCompleted
                        )

                        if lowercasedName == "saml-username" {
                            self.updateSAMLUsernameIfNeeded(cookie.value)
                        }
                    }
                }

                if let selectedArtifact = self.selectedArtifact,
                   !self.artifactGroups.flatMap(\ .artifacts).contains(selectedArtifact) {
                    self.selectedArtifact = self.artifactGroups.flatMap(\ .artifacts).first(where: { $0.isTokenCandidate })
                }
            }
        }
    }

    fileprivate func redact(_ url: URL?) -> String {
        guard let url else { return "about:blank" }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }

        let sensitiveKeys = Set([
            "token", "auth", "cookie", "code", "state", "session", "samlrequest", "samlresponse", "id_token", "access_token", "prelogin-cookie", "portal-userauthcookie"
        ])

        components.queryItems = components.queryItems?.map { item in
            if sensitiveKeys.contains(item.name.lowercased()) {
                return URLQueryItem(name: item.name, value: "<redacted>")
            }

            return item
        }

        return components.string ?? url.absoluteString
    }

    private func finalURLString(for url: URL?) -> String {
        redact(url)
    }

    private func artifactForCommand(_ kind: OpenConnectCommandKind) -> ArtifactRecord? {
        switch kind {
        case .preloginCookie:
            return preferredPreloginCookie
        case .portalUserauthCookie:
            return preferredPortalUserauthCookie
        case .legacyCookieOnStdin:
            return selectedArtifact
        }
    }

    private func defaultTokenName(for kind: OpenConnectCommandKind) -> String {
        switch kind {
        case .preloginCookie:
            return "prelogin-cookie"
        case .portalUserauthCookie:
            return "portal-userauthcookie"
        case .legacyCookieOnStdin:
            return "token"
        }
    }
}

private final class CommentXMLDelegate: NSObject, XMLParserDelegate {
    var foundTags: [(String, String)] = []
    private let cookieFieldNames = Set(["prelogin-cookie", "portal-userauthcookie"])

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElementName = elementName
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let lowercased = elementName.lowercased()
        if lowercased.hasPrefix("saml-") || cookieFieldNames.contains(lowercased) {
            foundTags.append((lowercased, currentText))
        }
        currentElementName = ""
        currentText = ""
    }

    private var currentElementName = ""
    private var currentText = ""
}

extension AppModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        captureArtifacts(fromURL: webView.url ?? URL(string: "about:blank")!, isAfterSAML: samlCompleted)
        log("Start: \(redact(webView.url))")
        syncArtifacts()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.url?.host == normalizedPortalComponents?.host {
            samlCompleted = true
            if let host = webView.url?.host {
                capturedServerHost = hostAndPort(from: host)
            }
        }

        captureArtifacts(fromURL: webView.url ?? URL(string: "about:blank")!, isAfterSAML: samlCompleted)
        log("Finish: \(redact(webView.url))")
        syncArtifacts()

        webView.evaluateJavaScript("document.documentElement.outerHTML.toString()") { [weak self] result, _ in
            Task { @MainActor in
                guard let self, let html = result as? String else { return }
                self.captureArtifacts(fromBody: html, sourceURL: self.finalURLString(for: webView.url), source: .htmlBody, isAfterSAML: self.samlCompleted)

                self.captureAllCookieLike(from: html, sourceURL: self.finalURLString(for: webView.url))
            }
        }

        webView.evaluateJavaScript("document.cookie") { [weak self] result, _ in
            Task { @MainActor in
                guard let self, let cookieString = result as? String, !cookieString.isEmpty else { return }
                self.log("JS document.cookie length: \(cookieString.count)")
                let pairs = cookieString.components(separatedBy: ";")
                for pair in pairs {
                    let trimmed = pair.trimmingCharacters(in: .whitespaces)
                    guard let separatorIndex = trimmed.firstIndex(of: "=") else { continue }
                    let name = String(trimmed[..<separatorIndex]).lowercased()
                    let value = String(trimmed[trimmed.index(after: separatorIndex)...])
                    if ArtifactName.exactNames.contains(name) {
                        self.addArtifact(name: name, value: value, domain: self.portalHostPort, source: .javaScriptCookie, sourceURL: self.finalURLString(for: webView.url), isAfterSAML: self.samlCompleted)
                        if name == "saml-username" { self.updateSAMLUsernameIfNeeded(value) }
                    }
                    if ArtifactName.cookieFieldNames.contains(name) {
                        self.addArtifact(name: name, value: value, domain: self.portalHostPort, source: .javaScriptCookie, sourceURL: self.finalURLString(for: webView.url), isAfterSAML: self.samlCompleted)
                    }
                }
            }
        }

        webView.evaluateJavaScript("""
            (function() {
                var forms = document.forms;
                for (var i = 0; i < forms.length; i++) {
                    var f = forms[i];
                    var hasSAML = f.querySelector('input[name="SAMLResponse"]');
                    var hasRelay = f.querySelector('input[name="RelayState"]');
                    if (hasSAML) {
                        return {
                            action: f.action || '',
                            method: (f.method || 'POST').toUpperCase(),
                            samlResponse: hasSAML.value || '',
                            relayState: hasRelay ? (hasRelay.value || '') : '',
                            hasRelayState: !!hasRelay
                        };
                    }
                }
                return null;
            })()
            """) { [weak self] result, _ in
            Task { @MainActor in
                guard let self else { return }
                guard let dict = result as? [String: Any],
                      let action = dict["action"] as? String, !action.isEmpty,
                      let samlResponse = dict["samlResponse"] as? String, !samlResponse.isEmpty else {
                    return
                }
                let relayState = dict["relayState"] as? String ?? ""
                let hasRelay = dict["hasRelayState"] as? Bool ?? false
                self.log("Detected SAMLResponse form: action=\(action) method=\(dict["method"] as? String ?? "POST") RelayState=\(hasRelay ? "yes" : "no") SAMLResponse=\(samlResponse.count) chars")
                self.log("Auto-submitting SAMLResponse form in WKWebView")
                self.webView.evaluateJavaScript("""
                    var forms = document.forms;
                    for (var i = 0; i < forms.length; i++) {
                        if (forms[i].querySelector('input[name="SAMLResponse"]')) {
                            forms[i].submit();
                            break;
                        }
                    }
                    """) { _, error in
                    if let error {
                        self.log("SAML form auto-submit failed: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        log("Navigation failed: \(error.localizedDescription)")
        syncArtifacts()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        log("Provisional navigation failed: \(error.localizedDescription)")
        syncArtifacts()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url {
            captureArtifacts(fromURL: url, isAfterSAML: samlCompleted)
        }

        log("Navigate: \(redact(navigationAction.request.url))")
        syncArtifacts()
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        log("Redirect: \(redact(webView.url))")
        syncArtifacts()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        if let httpResponse = navigationResponse.response as? HTTPURLResponse {
            let statusCode = httpResponse.statusCode
            log("Response: HTTP \(statusCode) url=\(redact(navigationResponse.response.url))")

            let sanitizedHeaders = sanitizeHeaders(httpResponse.allHeaderFields)
            log("Response headers: \(sanitizedHeaders)")

            captureArtifacts(fromHeaders: httpResponse.allHeaderFields, sourceURL: finalURLString(for: navigationResponse.response.url), isAfterSAML: samlCompleted)

            let setCookieValues = httpResponse.value(forHTTPHeaderField: "Set-Cookie")
            if let setCookie = setCookieValues {
                captureArtifacts(fromCookieHeader: setCookie, sourceURL: finalURLString(for: navigationResponse.response.url), isAfterSAML: samlCompleted)
            }
        }

        decisionHandler(.allow)
    }
}

private extension URL {
    func queryValue(for name: String) -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?
            .value
    }
}
