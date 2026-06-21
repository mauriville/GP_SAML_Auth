# AGENTS.md

## Project Identity

- App name: `gp-saml-auth-mac`
- Xcode target: `GP_SAML_Auth`
- Platform: native macOS (SwiftUI)
- Primary goal: **Generate a working OpenConnect command to authenticate to GlobalProtect VPN using Microsoft Entra ID (MSAL) SAML authentication.**

## Architecture

### File Structure

```
GP_SAML_Auth/
├── GP_SAML_Auth.xcodeproj/
├── GP_SAML_Auth/                              Source files (module root)
│   ├── GP_SAML_AuthApp.swift                  App entry point (WindowGroup → ContentView)
│   ├── OpenConnectCommandBuilder.swift        Static shell-command factory (never executed)
│   ├── Assets.xcassets/
│   ├── Model/
│   │   ├── ArtifactTypes.swift               Data types: PreloginResponse, XML parser, ArtifactRecord, AppError
│   │   └── AppModel.swift                    Central @MainActor ObservableObject: state, extraction, delegation
│   └── Views/
│       ├── ContentView.swift                 Root NavigationSplitView wiring (sidebar | detail)
│       ├── SidebarView.swift                 Portal input, prelogin display, command UI, navigation log
│       └── DetailView.swift                  WKWebView + artifact list with provenance metadata
```

### Key Types

| Type | File | Role |
|------|------|------|
| `AppModel` | `Model/AppModel.swift` | Central state & logic. Owns `WKWebView`, `URLSession`, runs prelogin, captures artifacts, generates commands. Conforms to `WKNavigationDelegate`. |
| `ArtifactRecord` | `Model/ArtifactTypes.swift` | A single captured token/cookie/value with provenance: `name`, `value`, `domain`, `source` (where found), `sourceURL`, `capturedAt`, `isAfterSAMLCompletion`, `candidateRank` (0=high, 1=artifact, 2=unknown, 3+=ignored). |
| `ArtifactName` | `Model/ArtifactTypes.swift` | Static namespace. `exactNames` = `["saml-username", "prelogin-cookie", "portal-userauthcookie", "saml-auth-status", "saml-slo"]`. Only values matching exact names are trusted. |
| `ArtifactSource` | `Model/ArtifactTypes.swift` | Enum tagging origin: `responseHeader`, `urlQuery`, `htmlBody`, `hiddenInput`, `htmlComment`, `xmlBody`, `cookieStore`, `javaScriptCookie`, `manualSAMLPostResponse`. |
| `PreloginXMLParser` | `Model/ArtifactTypes.swift` | SAX parser for GP prelogin XML. Extracts all fields and base64-decodes `saml-request` into a SAML URL. |
| `OpenConnectCommandBuilder` | Root | Static factory. Builds `printf '%s\n' ... \| sudo openconnect ...` strings. Three modes: prelogin-cookie (recommended), portal-userauthcookie, legacy cookie-on-stdin. Never executed. |
| `ContentView` | `Views/ContentView.swift` | Root view. Owns `@StateObject AppModel`. Passes bindings to `SidebarView` and model to `DetailView`. |
| `SidebarView` | `Views/SidebarView.swift` | Portal + SAML username fields, prelogin button, prelogin response display, command picker + text + copy buttons, navigation log. |
| `DetailView` | `Views/DetailView.swift` | `WebView` (NSViewRepresentable wrapper), selected artifact header, hint text, `ArtifactListView` + `ArtifactRow` + `ArtifactBadge`. |

## Auth Flow (Extraction Pipeline)

The app performs the GlobalProtect SAML/MSAL login flow without connecting the VPN.

```
1. Prelogin (URLSession)
   POST https://<portal>/global-protect/prelogin.esp?tmp=tmp&clientVer=4100&clientos=Mac
   → Parse XML: status, saml-request, region, saml-auth-method, saml-auth-status, saml-slo, saml-username
   → Base64-decode saml-request → SAML redirect URL

2. SAML Login (WKWebView)
   Load decoded SAML URL in embedded WKWebView
   → Microsoft/Azure AD login pages
   → After login, Microsoft posts back a hidden form with SAMLResponse + RelayState

3. SAMLResponse Form Detection (JavaScript)
   After every page load, evaluate:
   document.forms → find input[name="SAMLResponse"]
   → Extract action, method, SAMLResponse, RelayState

4. Manual SAMLResponse POST (URLSession)
   When SAMLResponse form detected:
   POST <form action>
   Content-Type: application/x-www-form-urlencoded
   Body: SAMLResponse=<urlencoded>&RelayState=<urlencoded>
   → Capture response headers, Set-Cookie, body

5. Artifact Extraction (8 sources)
   ┌─ responseHeader       HTTP response header name/value
   ├─ urlQuery             URL query parameters
   ├─ htmlBody             document.documentElement.outerHTML
   ├─ hiddenInput          <input type="hidden" name="..." value="...">
   ├─ htmlComment          <!-- ... --> patterns
   ├─ xmlBody              XML tag/pair patterns
   ├─ cookieStore          WKHTTPCookieStore.getAllCookies()
   ├─ javaScriptCookie     document.cookie
   └─ manualSAMLPostResponse  Response from manual SAML POST

   Only exact names from ArtifactName.exactNames are captured.
   Token-looking strings without proven key names → classified as "unknown-token" (not trusted).
```

### Artifact Confidence

| Rank | Criteria | Badge |
|------|----------|-------|
| 0 (High) | Exact name: `prelogin-cookie`, `portal-userauthcookie`, `saml-username` | Green "High" |
| 1 (Artifact) | Exact name: `saml-auth-status`, `saml-slo` | Blue "Artifact" |
| 2 (Unknown) | Regex-matched token-like value with no exact key proof | Orange "Unknown" |
| 3+ | Everything else | No badge |

## Command Generation

Only generates recommended commands when exact `prelogin-cookie` or `portal-userauthcookie` artifacts have been captured. Otherwise shows `# Recommended command unavailable`.

### Recommended (prelogin-cookie)
```bash
sudo -v

PORTAL='vpn.example.com:443'
SAML_USER='user@example.com'
PRELOGIN_COOKIE='<value>'

echo "$PRELOGIN_COOKIE" | sudo openconnect \
  --useragent="PAN GlobalProtect" \
  --protocol=gp \
  --user="$SAML_USER" \
  --os=mac-intel \
  --usergroup='gateway:prelogin-cookie' \
  --passwd-on-stdin \
  -vvv \
  "$PORTAL"
```

> **Why gateway not portal?** The SAML auth now uses the gateway prelogin endpoint (`/ssl-vpn/prelogin.esp`) first, which produces a cookie that the gateway's `/ssl-vpn/login.esp` accepts directly. No portal→gateway chain needed.

### Recommended (portal-userauthcookie)
Same pattern but `--usergroup='portal:portal-userauthcookie'` and variable `PORTAL_USERAUTHCOOKIE`.

### Legacy (not recommended)
```bash
sudo -v
printf '%s\n' "$TOKEN" | sudo openconnect --protocol=gp --cookie-on-stdin -vvv "$PORTAL"
```

## SAML Username Handling

- If `saml-username` is found in XML/headers/URL/HTML, it is captured and auto-filled.
- If not found, the user must enter their corporate email manually.
- A warning is shown when empty: *"OpenConnect usually needs the SAML username."*

## Security Constraints

- **SAMLResponse, prelogin-cookie, portal-userauthcookie, and RelayState values are redacted in all logs.**
- The `samlResponse` value from form detection is only logged as a character count, never as text.
- Sensitive HTTP headers (`set-cookie`, `authorization`, `cookie`, `sessid`, `x-saml`, etc.) are redacted in logs.
- Sensitive URL query parameters (`token`, `auth`, `cookie`, `code`, `state`, `session`, `samlrequest`, `samlresponse`, `id_token`, `access_token`, `prelogin-cookie`, `portal-userauthcookie`) are redacted.
- Copied commands intentionally contain full token values — this is an explicit user action.
- No credentials or tokens are persisted to disk.

## Non-Goals (Hard Constraints)

- Do **not** execute `sudo`.
- Do **not** execute OpenConnect.
- Do **not** establish a VPN connection.
- Do **not** implement `NetworkExtension`.
- Do **not** add a privileged helper.
- Do **not** change DNS or routes.
- Do **not** spoof HIP reports.
- Do **not** bypass TLS validation.
- Do **not** persist SAMLResponse, cookies, or tokens.
- This is a local inspection/token-capture tool, never a VPN client.

## Implementation Conventions

- All model types are in `Model/`. All SwiftUI views are in `Views/`.
- `AppModel` is `@MainActor`. UI views observe it via `@ObservedObject` or `@StateObject`.
- Prefer small, focused types. Avoid unnecessary abstraction layers.
- Shell commands use safe single-quote escaping (`'` → `'"'"'`).
- Regex uses `NSRegularExpression` with `[.caseInsensitive, .dotMatchesLineSeparators]`.
- WKWebView configuration uses `.default()` website data store.
- URLSession for prelogin and manual POST uses `.ephemeral` configuration.

## Reference Implementation

The macOS-native architecture is modeled after [gp-saml-gui](https://github.com/dlenski/gp-saml-gui) (Python/GTK/WebKit2GTK, Linux) by Dan Lenski, which pioneered this SAML auth flow for GlobalProtect + OpenConnect. The extraction pipeline, artifact names, and OpenConnect command shape are directly aligned with that reference.
