# gp-saml-auth-mac

`gp-saml-auth-mac` is a native macOS SwiftUI app for collecting candidate GlobalProtect SAML/auth cookies.

## What This App Is

- This is not a VPN client.
- This app does not connect the VPN.
- This app only captures SAML/auth cookies that you can test manually afterward.
- OpenConnect is required for manual tunnel testing.

## Safety Notes

- Tokens and auth cookies are sensitive secrets.
- Navigation logs must redact tokens and similar secret query parameters.
- Do not share copied cookies or generated commands with embedded secrets.

## Features

- Portal input with placeholder default
- Prelogin request against:
  - `https://<portal>/global-protect/prelogin.esp`
  - fallback `https://<portal>/ssl-vpn/prelogin.esp`
- XML parsing for:
  - `status`
  - `saml-default-browser`
  - `saml-auth-method`
  - `saml-request`
  - `region`
  - `reference-id`
- Base64 decode of `saml-request`
- Native `WKWebView` SAML login flow
- Cookie capture from `WKHTTPCookieStore`
- Cookie grouping by domain
- Candidate token identification
- Copy selected token
- Generated OpenConnect command that is displayed only and never executed

## Manual Token Test With OpenConnect

1. Run the app.
2. Enter the portal if you do not want the default.
3. Click `Prelogin`.
4. Complete the SAML flow inside the embedded web view.
5. Review cookies grouped by domain.
6. Capture or enter the SAML username.
7. Select a preferred artifact, ideally `prelogin-cookie` or `portal-userauthcookie`.
8. Manually test it with OpenConnect using one of the displayed command patterns.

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

The app generates this command for you but does not execute it.

## Troubleshooting

- If OpenConnect shows `auth-failed-password-empty`, the token was not received as stdin/password. Run `sudo -v` before piping and use `printf '%s\n'`.
- If OpenConnect shows plain `auth-failed`, the token may be expired, wrong, or the wrong usergroup was selected.
- For GlobalProtect SAML, prefer:
  - `--passwd-on-stdin` with `--usergroup gateway:prelogin-cookie`
  - `--passwd-on-stdin` with `--usergroup portal:portal-userauthcookie`
- `--cookie-on-stdin` is not the preferred path for this portal.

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

## Reference

This project is inspired by and shares its architecture with [gp-saml-gui](https://github.com/dlenski/gp-saml-gui) by Dan Lenski, the reference SAML helper for GlobalProtect on Linux. Both tools:

1. Fetch the GP prelogin XML
2. Parse and base64-decode `saml-request`
3. Open the SAML IdP login in an embedded web view
4. Detect the SAMLResponse form after authentication
5. Capture `prelogin-cookie`, `portal-userauthcookie`, `saml-username`, `saml-auth-status`, and `saml-slo`
6. Generate a ready-to-use OpenConnect command with `--passwd-on-stdin`

Key difference: gp-saml-gui targets Linux (Python, GTK, WebKit2GTK) while gp-saml-auth-mac targets macOS natively (Swift, SwiftUI, WKWebView).
