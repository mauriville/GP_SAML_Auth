# gp-saml-auth-mac

`gp-saml-auth-mac` is a native macOS SwiftUI debug tool for inspecting and troubleshooting GlobalProtect SAML authentication flows and generating ready-to-use OpenConnect test commands.

## What This App Is

- This is not a VPN client.
- This is a debug and inspection tool for GlobalProtect SAML login.
- This app does not connect the VPN.
- This app helps troubleshoot prelogin responses, SAML redirects, captured cookies, and artifact extraction.
- It captures SAML/auth artifacts for manual testing and validation.
- OpenConnect is required for manual tunnel testing.

## Safety Notes

- Tokens and auth cookies are sensitive secrets.
- Navigation logs redact tokens, sensitive headers, and secret query parameters.
- Do not share copied cookies or generated commands with embedded secrets.
- No credentials or tokens are persisted to disk (except saved account labels, portal, and email in UserDefaults).

## Main Use Cases

- Debug Microsoft Entra ID / Azure AD SAML redirects inside the embedded browser flow
- Verify whether `prelogin-cookie` or `portal-userauthcookie` is actually returned by the portal or gateway
- Inspect navigation logs, response headers, cookies, and artifact provenance during login
- Validate which OpenConnect command shape works for a given GlobalProtect deployment

### Account Management
- Save portal + SAML username combos with a custom label
- Sidebar lists all saved accounts with selection and deletion
- Click a saved account to restore portal and email inputs

### Prelogin
- POST request to the GP prelogin endpoint (tries `/ssl-vpn/prelogin.esp` first, falls back to `/global-protect/prelogin.esp`)
- Full XML parsing for: `status`, `saml-default-browser`, `saml-auth-method`, `saml-request`, `region`, `reference-id`, `saml-auth-status`, `saml-slo`, `saml-username`
- Base64 decode of `saml-request` into the SAML IdP redirect URL

### SAML Login (separate window)
- SAML IdP login opens in a dedicated WKWebView window
- Supports Microsoft Entra ID (Azure AD) multi-factor authentication
- Auto-detects and submits the SAMLResponse form after successful login
- Evaluates `document.cookie` JavaScript for additional artifact extraction

### Artifact Extraction (9 sources)
Captures artifacts from:

| Source | Description |
|--------|-------------|
| `responseHeader` | HTTP response headers |
| `urlQuery` | URL query parameters |
| `htmlBody` | `document.documentElement.outerHTML` |
| `hiddenInput` | `<input type="hidden">` elements |
| `htmlComment` | XML-like tags inside `<!-- -->` comments |
| `xmlBody` | XML tag/value pairs in response bodies |
| `cookieStore` | WKHTTPCookieStore browser cookies |
| `javaScriptCookie` | `document.cookie` values |
| `manualSAMLPostResponse` | Response from SAMLResponse POST |

### Artifact Confidence
Only exact-name artifacts (`prelogin-cookie`, `portal-userauthcookie`, `saml-username`, `saml-auth-status`, `saml-slo`) are trusted for command generation. Token-looking strings without proven key names are classified as `unknown-token` so you can inspect them without treating them as valid login material.

| Rank | Criteria | Badge |
|------|----------|-------|
| 0 (High) | Exact name: `prelogin-cookie`, `portal-userauthcookie`, `saml-username` | Green "High" |
| 1 (Artifact) | Exact name: `saml-auth-status`, `saml-slo` | Blue "Artifact" |
| 2 (Unknown) | Regex-matched token-like value with no exact key proof | Orange "Unknown" |

### Generated OpenConnect Commands
Three OpenConnect test command patterns are generated (displayed only, never executed):

1. **Prelogin Cookie** (recommended) — `--usergroup='gateway:prelogin-cookie'`
2. **Portal Userauth** (recommended) — `--usergroup='portal:portal-userauthcookie'`
3. **Legacy Cookie** (fallback) — `--cookie-on-stdin`

If `prelogin-cookie` or `portal-userauthcookie` has not been captured, the recommended commands show `# Recommended command unavailable` instead.

### UI
- `NavigationSplitView` with account sidebar and detail form
- Toolbar buttons: SAML Login window, Artifacts sheet, Navigation Log sheet
- Inline command picker with copy buttons for all three patterns
- Navigation Log and Artifacts views expose captured state for troubleshooting

## Manual Debug/Test Flow With OpenConnect

1. Run the app.
2. Enter the portal (or select a saved account from the sidebar).
3. Enter your SAML username (auto-filled if `saml-username` was captured).
4. Click **Prelogin**.
5. Complete the SAML login flow in the window that opens.
6. Review captured artifacts via the **Artifacts** toolbar button.
7. Select a preferred artifact — ideally `prelogin-cookie` or `portal-userauthcookie`.
8. Copy the generated test command and run it manually in a terminal.

Recommended `prelogin-cookie` pattern:

```bash
sudo -v

PORTAL='vpn.example.com:443'
SAML_USER='user@example.com'
PRELOGIN_COOKIE='<TOKEN>'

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

Recommended `portal-userauthcookie` pattern:

```bash
sudo -v

PORTAL='vpn.example.com:443'
SAML_USER='user@example.com'
PORTAL_USERAUTHCOOKIE='<TOKEN>'

echo "$PORTAL_USERAUTHCOOKIE" | sudo openconnect \
  --useragent="PAN GlobalProtect" \
  --protocol=gp \
  --user="$SAML_USER" \
  --os=mac-intel \
  --usergroup='portal:portal-userauthcookie' \
  --passwd-on-stdin \
  -vvv \
  "$PORTAL"
```

Legacy fallback pattern:

```bash
sudo -v

PORTAL='vpn.example.com:443'
TOKEN='<TOKEN>'

echo "$TOKEN" | sudo openconnect --useragent="PAN GlobalProtect" --protocol=gp --cookie-on-stdin -vvv "$PORTAL"
```

The app generates these test commands for you but does not execute them.

## Troubleshooting

- If OpenConnect shows `auth-failed-password-empty`, the token was not received as stdin/password. Run `sudo -v` before piping and use `echo` (not `printf`).
- If OpenConnect shows plain `auth-failed`, the token may be expired, wrong, or the wrong usergroup was selected.
- If a recommended command is unavailable, the SAML flow did not capture an exact `prelogin-cookie` or `portal-userauthcookie` yet.
- For GlobalProtect SAML, prefer `--passwd-on-stdin` with `--usergroup gateway:prelogin-cookie` or `--usergroup portal:portal-userauthcookie`.
- `--cookie-on-stdin` is not the preferred path for this portal.
- If the SAML login window doesn't open, check that the prelogin succeeded and the SAML URL was decoded.
- Use the Navigation Log sheet to inspect redirects, response codes, and redacted headers during the flow.
- Use the Artifacts sheet to confirm the source and confidence of captured values before testing them with OpenConnect.

## Explicit Non-Goals

- No `sudo` execution
- No OpenConnect execution
- No VPN connection management
- No `NetworkExtension`
- No privileged helper
- No DNS changes
- No route changes
- No HIP spoofing
- No TLS bypass

## License

This project is licensed under the GNU General Public License v3.0. See `LICENSE`.

## Reference

This project is inspired by and shares its architecture with [gp-saml-gui](https://github.com/dlenski/gp-saml-gui) by Dan Lenski, the reference SAML helper for GlobalProtect on Linux. Both tools:

1. Fetch the GP prelogin XML
2. Parse and base64-decode `saml-request`
3. Open the SAML IdP login in an embedded web view
4. Detect the SAMLResponse form after authentication
5. Capture `prelogin-cookie`, `portal-userauthcookie`, `saml-username`, `saml-auth-status`, and `saml-slo`
6. Generate a ready-to-use OpenConnect command with `--passwd-on-stdin`

Key difference: gp-saml-gui targets Linux (Python, GTK, WebKit2GTK) while gp-saml-auth-mac targets macOS natively (Swift, SwiftUI, WKWebView).
