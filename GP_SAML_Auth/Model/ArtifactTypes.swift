import Foundation
import SwiftUI

struct PreloginResponse {
    let status: String
    let samlDefaultBrowser: String
    let samlAuthMethod: String
    let samlRequest: String
    let region: String
    let referenceID: String
    let samlAuthStatus: String
    let samlUsername: String
    let samlSLO: String
    let decodedSAMLURL: URL?

    static let empty = PreloginResponse(
        status: "",
        samlDefaultBrowser: "",
        samlAuthMethod: "",
        samlRequest: "",
        region: "",
        referenceID: "",
        samlAuthStatus: "",
        samlUsername: "",
        samlSLO: "",
        decodedSAMLURL: nil
    )
}

final class PreloginXMLParser: NSObject, XMLParserDelegate {
    private var values: [String: String] = [:]
    private var currentText = ""

    static func parse(xml: String) throws -> PreloginResponse {
        let delegate = PreloginXMLParser()
        guard let data = xml.data(using: .utf8) else {
            throw AppError.invalidXMLData
        }

        let parser = XMLParser(data: data)
        parser.delegate = delegate

        guard parser.parse() else {
            throw parser.parserError ?? AppError.invalidXML
        }

        let samlRequest = delegate.values["saml-request"]?.trimmed ?? ""
        let decodedURL = Data(base64Encoded: samlRequest)
            .flatMap { String(data: $0, encoding: .utf8) }
            .flatMap(URL.init(string:))

        return PreloginResponse(
            status: delegate.values["status"]?.trimmed ?? "",
            samlDefaultBrowser: delegate.values["saml-default-browser"]?.trimmed ?? "",
            samlAuthMethod: delegate.values["saml-auth-method"]?.trimmed ?? "",
            samlRequest: samlRequest,
            region: delegate.values["region"]?.trimmed ?? "",
            referenceID: delegate.values["reference-id"]?.trimmed ?? "",
            samlAuthStatus: delegate.values["saml-auth-status"]?.trimmed ?? "",
            samlUsername: delegate.values["saml-username"]?.trimmed ?? "",
            samlSLO: delegate.values["saml-slo"]?.trimmed ?? "",
            decodedSAMLURL: decodedURL
        )
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        values[elementName] = currentText
        currentText = ""
    }
}

enum ArtifactName {
    static let exactNames = [
        "saml-username",
        "prelogin-cookie",
        "portal-userauthcookie",
        "saml-auth-status",
        "saml-slo"
    ]

    static let cookieFieldNames = [
        "prelogin-cookie",
        "portal-userauthcookie"
    ]
}

enum ArtifactSource: String {
    case responseHeader = "response-header"
    case urlQuery = "url-query"
    case htmlBody = "html-body"
    case hiddenInput = "hidden-input"
    case htmlComment = "html-comment"
    case xmlBody = "xml-body"
    case cookieStore = "cookie-store"
    case javaScriptCookie = "js-cookie"
    case manualSAMLPostResponse = "manual-saml-post"
}

struct ArtifactGroup: Identifiable {
    let id: String
    let domain: String
    let artifacts: [ArtifactRecord]

    static func makeGroups(from artifacts: [ArtifactRecord]) -> [ArtifactGroup] {
        Dictionary(grouping: artifacts, by: \ .domain)
            .map { domain, records in
                ArtifactGroup(id: domain, domain: domain, artifacts: records.sorted(by: ArtifactRecord.sortComparator))
            }
            .sorted { $0.domain.localizedCaseInsensitiveCompare($1.domain) == .orderedAscending }
    }
}

struct ArtifactRecord: Identifiable, Equatable {
    let id: String
    let name: String
    let value: String
    let domain: String
    let source: ArtifactSource
    let sourceURL: String
    let capturedAt: Date
    let isAfterSAMLCompletion: Bool
    let normalizedName: String
    let candidateRank: Int

    init(name: String, value: String, domain: String, source: ArtifactSource, sourceURL: String, capturedAt: Date, isAfterSAMLCompletion: Bool) {
        self.name = name
        self.value = value
        self.domain = domain
        self.source = source
        self.sourceURL = sourceURL
        self.capturedAt = capturedAt
        self.isAfterSAMLCompletion = isAfterSAMLCompletion
        normalizedName = name.lowercased()
        id = "\(domain)|\(normalizedName)|\(source.rawValue)|\(value)"

        switch normalizedName {
        case "prelogin-cookie", "portal-userauthcookie", "saml-username":
            candidateRank = 0
        case "saml-auth-status", "saml-slo":
            candidateRank = 1
        case "unknown-token":
            candidateRank = 2
        default:
            candidateRank = 3
        }
    }

    var isPreferredOpenConnectArtifact: Bool {
        normalizedName == "prelogin-cookie" || normalizedName == "portal-userauthcookie"
    }

    var isTokenCandidate: Bool {
        candidateRank < 3
    }

    var candidateLabel: String? {
        switch candidateRank {
        case 0:
            return "High"
        case 1:
            return "Artifact"
        case 2:
            return "Unknown"
        default:
            return nil
        }
    }

    var badgeColor: Color {
        switch candidateRank {
        case 0:
            return .green
        case 1:
            return .blue
        case 2:
            return .orange
        default:
            return .secondary
        }
    }

    static let sortComparator: (ArtifactRecord, ArtifactRecord) -> Bool = { lhs, rhs in
        if lhs.candidateRank != rhs.candidateRank {
            return lhs.candidateRank < rhs.candidateRank
        }

        if lhs.normalizedName == "prelogin-cookie" && rhs.normalizedName == "portal-userauthcookie" {
            return true
        }
        if rhs.normalizedName == "prelogin-cookie" && lhs.normalizedName == "portal-userauthcookie" {
            return false
        }

        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

enum AppError: LocalizedError {
    case emptyPortal
    case invalidPortal
    case invalidResponse
    case httpStatus(Int)
    case invalidXMLData
    case invalidXML
    case invalidSAMLRequest
    case preloginFailed

    var errorDescription: String? {
        switch self {
        case .emptyPortal:
            return "Enter a portal hostname before running prelogin."
        case .invalidPortal:
            return "The portal value is invalid."
        case .invalidResponse:
            return "The portal returned an invalid response."
        case let .httpStatus(statusCode):
            return "Prelogin failed with HTTP status \(statusCode)."
        case .invalidXMLData:
            return "The prelogin response was not valid UTF-8 XML."
        case .invalidXML:
            return "The prelogin response XML could not be parsed."
        case .invalidSAMLRequest:
            return "The prelogin response did not contain a valid base64 SAML request URL."
        case .preloginFailed:
            return "Prelogin failed."
        }
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func ifEmpty(_ fallback: String) -> String {
        isEmpty ? fallback : self
    }
}
