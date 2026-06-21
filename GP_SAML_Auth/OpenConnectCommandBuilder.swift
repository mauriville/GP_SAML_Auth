import Foundation

struct OpenConnectCommandInput {
    let portal: String
    let samlUsername: String
    let tokenValue: String
    let tokenName: String
    let verbose: Bool
}

enum OpenConnectCommandKind {
    case preloginCookie
    case portalUserauthCookie
    case legacyCookieOnStdin
}

final class OpenConnectCommandBuilder {
    static func build(
        input: OpenConnectCommandInput,
        kind: OpenConnectCommandKind
    ) -> String {
        let verboseFlag = input.verbose ? " \\\n  -vvv" : ""
        let escapedPortal = shellSingleQuote(input.portal)
        let escapedUser = shellSingleQuote(input.samlUsername)
        let escapedToken = shellSingleQuote(input.tokenValue)

        switch kind {
        case .preloginCookie:
            return [
                "sudo -v",
                "",
                "echo \(escapedToken) | sudo openconnect \\",
                "  --useragent=\"PAN GlobalProtect\" \\",
                "  --protocol=gp \\",
                "  --user=\(escapedUser) \\",
                "  --os=mac-intel \\",
                "  --usergroup='gateway:prelogin-cookie' \\",
                "  --passwd-on-stdin\(verboseFlag) \\",
                "  \(escapedPortal)"
            ].joined(separator: "\n")

        case .portalUserauthCookie:
            return [
                "sudo -v",
                "",
                "printf '%s\\n\\n%s\\n' \(escapedToken) \(escapedToken) | sudo openconnect \\",
                "  --useragent=\"PAN GlobalProtect\" \\",
                "  --protocol=gp \\",
                "  --user=\(escapedUser) \\",
                "  --os=mac-intel \\",
                "  --usergroup='portal:portal-userauthcookie' \\",
                "  --passwd-on-stdin\(verboseFlag) \\",
                "  \(escapedPortal)"
            ].joined(separator: "\n")

        case .legacyCookieOnStdin:
            return [
                "sudo -v",
                "",
                "echo \(escapedToken) | sudo openconnect --useragent=\"PAN GlobalProtect\" --protocol=gp --cookie-on-stdin\(input.verbose ? " -vvv" : "") \(escapedPortal)"
            ].joined(separator: "\n")
        }
    }

    static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}
