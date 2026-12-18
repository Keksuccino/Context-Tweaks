# Testing Guidelines

## Building and Installing

The project builds without signing. Sign the extension with its entitlements first, then the app, with the same identity every time:

```bash
xcodebuild -project ContextTweaks.xcodeproj -scheme ContextTweaks -configuration Release -derivedDataPath <DerivedData> ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build
APP="<DerivedData>/Build/Products/Release/Context Tweaks.app"
codesign --force --sign "Context Tweaks Local Signing" --entitlements ContextTweaksFinderExtension/ContextTweaksFinderExtension.entitlements "$APP/Contents/PlugIns/Context Tweaks Finder Extension.appex"
codesign --force --sign "Context Tweaks Local Signing" --entitlements ContextTweaks/ContextTweaks.entitlements "$APP"
```

"Context Tweaks Local Signing" is a self-signed code-signing certificate in the login keychain. macOS identifies the app by that certificate, so privacy permissions such as Accessibility survive new builds. To create it on another Mac:

```bash
cat > cert.cnf <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Context Tweaks Local Signing
[ext]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 3650 -config cert.cnf
/usr/bin/openssl pkcs12 -export -inkey key.pem -in cert.pem -out identity.p12 -name "Context Tweaks Local Signing" -passout pass:<temporary password>
security import identity.p12 -k ~/Library/Keychains/login.keychain-db -P <temporary password> -T /usr/bin/codesign
```

Then move `key.pem` and `identity.p12` to the Trash. `/usr/bin/openssl` (LibreSSL) writes a `.p12` that `security` can read. Signing ad hoc (`--sign -`) also works, but then macOS asks for every permission again after each build.

After replacing the app in `/Applications`, register it with `lsregister -f` and reload the extension with `pluginkit -e ignore -i com.timsc.ContextTweaks.FinderExtension`, then `pluginkit -e use -i com.timsc.ContextTweaks.FinderExtension`.

## Previewing Windows Without Finder

The app's executable shows its windows with sample content:

```bash
"Context Tweaks.app/Contents/MacOS/ContextTweaks" --preview <scene> [paths…] [--offscreen] [--seconds <n>]
```

| Scene | Shows |
|---|---|
| `progress` | The progress panel with a running copy, a running extraction and a finished checksum. |
| `conflict` | The alert for an existing item. |
| `error` | An error alert. |
| `open-files [paths…]` | What's Using This? for the given paths (the home folder without paths). It runs the real scan. |
| `picker` | The Choose Folder panel. |

The harness prints `window <number> <width>x<height>` for every window after 1.5 seconds. Capture one with `screencapture -x -o -l <number> out.png`. `--offscreen` moves the windows off all screens first; captures still work. The harness quits after `--seconds` (8 by default).

## Sending Requests Without Finder

The extension hands every file operation to the app as a `contexttweaks://<action>?…` URL (see `Shared/AppRequest.swift` for the actions and fields). The app only runs requests that carry the key from `~/Library/Application Support/Context Tweaks/.request-key`:

```bash
KEY=$(cat "$HOME/Library/Application Support/Context Tweaks/.request-key")
open -g -a "<path to the built app>" "contexttweaks://copy?key=$KEY&item=/path/to/file&destination=/path/to/folder"
```

Percent-encode the paths. `open -a` sends the request to that exact build instead of the installed one.

## Testing the Finder Menus

Finder Sync menus only exist inside Finder. Finder's accessibility API can open them: `AXShowMenu` on an item's name field (or on the file view for the empty area) opens the context menu, its `AXMenuItem` children list the entries, and `AXPress` runs one. Finder adds the extension's entries a moment after the menu opens, so wait about half a second before reading them. Sidebar rows don't support `AXShowMenu`, and in list view it doesn't open the empty area's menu; switch the window to icon view for that.

## Things to Know

- If an ad-hoc signed build was ever allowed Accessibility, macOS refuses later builds and doesn't show its prompt again. `tccutil reset Accessibility com.timsc.ContextTweaks` clears the old entry.
- Rename mode asks for Accessibility once per installed build. To test file creation without that prompt, set the `AccessibilityPromptedBuild` default of `com.timsc.ContextTweaks` to the value `AccessibilityAccess` computes, and delete it again afterwards.
- Finder draws the extension's menu images as they are and ignores the template flag, so symbols get the menu text color baked in (`ContextMenuBuilder.symbolImage`). Check icon changes in a dark menu, on the desktop as well as in a window, including entries with submenus.
- Neither the sandboxed extension nor apps without Full Disk Access can read Finder's sidebar storage. The app saves the favorites to `Sidebar Favorites.plist` in the shared folder on every run; the extension asks for an update when that copy is older than five minutes.
