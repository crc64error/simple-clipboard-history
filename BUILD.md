# Building Simple Clipboard History

This guide walks you through building the Mac app from source, from opening the project to installing it on your Mac. The iPhone target is a separate scheme. Steps for that build are in [IOS.md](IOS.md). Use the Mac scheme if you are testing the menu bar app.

## Prerequisites

Before you begin, ensure you have:

- **macOS 15.5 or later** to run the app (that is the deployment target)
- **Xcode 16.4 or later** (download from the Mac App Store)
- **An Apple Developer account**
  - Code signing needs a development certificate
  - Mac App Store upload needs a paid Apple Developer Program membership
  - This project is set to team `UURCK7YHDX` and bundle ID `com.xxaix.Simple-Clipboard-History`
  - Sign up at [developer.apple.com](https://developer.apple.com)

## Step-by-Step Build Instructions

### 1. Get the Source Code

```bash
# Clone the repository
git clone https://github.com/crc64error/simple-clipboard-history.git

# Navigate to the project directory
cd simple-clipboard-history
```

### 2. Open the Project in Xcode

```bash
# Open the Xcode project
open "Simple Clipboard History.xcodeproj"
```

Alternatively, you can:
- Launch Xcode
- Select "Open a project or file"
- Navigate to `Simple Clipboard History.xcodeproj` and open it

### 3. Configure Code Signing

Code signing is required for the app to run on macOS.

1. **Select the Project**
   - In the left sidebar (Project Navigator), click the top-level project icon
   - It should be named "Simple Clipboard History"

2. **Select the Target**
   - In the main editor area, you'll see "TARGETS" list
   - Select "Simple Clipboard History" (the app icon)

3. **Go to Signing & Capabilities Tab**
   - Click the "Signing & Capabilities" tab at the top

4. **Configure Your Team**
   - Find "Team" dropdown
   - Select your Apple ID / team
   - If you don't see your team:
     - Click "Add an Account..."
     - Sign in with your Apple ID
     - Return to this dropdown

5. **Automatic Signing** (Recommended)
   - Ensure "Automatically manage signing" is checked
   - Xcode will create a provisioning profile automatically
   - You should see "Provisioning Profile: Xcode Managed Profile"

### 4. Build the App

#### Option A: Build for Testing (Debug)

```bash
# Build from command line
xcodebuild -project "Simple Clipboard History.xcodeproj" \
           -scheme "Simple Clipboard History" \
           -configuration Debug \
           build
```

Or in Xcode:
- Press `Command+B`
- Or: Menu bar → `Product` → `Build`

The app will be built to:
```
~/Library/Developer/Xcode/DerivedData/Simple_Clipboard_History-*/Build/Products/Debug/Simple Clipboard History.app
```

#### Option B: Build for Release

For a production-ready build:

```bash
# Build Release version
xcodebuild -project "Simple Clipboard History.xcodeproj" \
           -scheme "Simple Clipboard History" \
           -configuration Release \
           build
```

Or in Xcode:
- Menu bar → `Product` → `Scheme` → `Edit Scheme`
- Select "Run" in the left sidebar
- Change "Build Configuration" to "Release"
- Close the dialog
- Press `Command+B` to build

The Release build will be at:
```
~/Library/Developer/Xcode/DerivedData/Simple_Clipboard_History-*/Build/Products/Release/Simple Clipboard History.app
```

### 5. Run the App

#### From Xcode (easiest for development)

- Press `Command+R`
- Or: Menu bar → `Product` → `Run`

The app will launch with the debugger attached. You can see console output in Xcode.

#### From Finder

1. Find the built app:
   ```bash
   # For Debug builds
   cd ~/Library/Developer/Xcode/DerivedData
   find . -name "Simple Clipboard History.app" -path "*/Debug/*"
   ```

2. Double-click the app to run it

### 6. First launch

The app is sandboxed and does not show a Dock icon. On first launch a welcome window points at the menu bar icon and explains the clipboard prompt.

1. **Welcome window**
   - Read it, then click Continue
   - Clipboard monitoring starts after that window closes

2. **Clipboard access**
   - macOS 15.4 and later shows a prompt the first time the app reads the clipboard
   - Choose **Always Allow**
   - If you choose Deny, the menu shows "Clipboard access is off — open Settings"
   - The pane is System Settings → Privacy & Security → Paste from Other Apps

3. **Accessibility is optional**
   - History, the hotkey, and copying an item work without it
   - Turn on **Paste Automatically** in the menu only if you want the app to send ⌘V
   - That asks for Accessibility. If it is not granted, choosing an item still copies it and shows "Copied — press ⌘V"

### 7. What the sandbox changes

App Sandbox is on (`com.apple.security.app-sandbox`). There is no Apple Events entitlement and no network entitlement.

- The global hotkey uses Carbon `RegisterEventHotKey` and does not need Accessibility
- Clipboard polling uses `NSPasteboard` and works in the sandbox, subject to the privacy prompt above
- Launch at Login uses `SMAppService` and stays off until the menu item is enabled
- Touch ID / password uses LocalAuthentication
- The encryption key is a data-protection Keychain item (`kSecUseDataProtectionKeychain`, after first unlock, this device only)
- The history file is in the app container: `~/Library/Containers/com.xxaix.Simple-Clipboard-History/Data/Library/Application Support/Simple Clipboard History/history.enc`
- History saved by an older unsandboxed build is not migrated

### 8. Version and privacy metadata

The app target is version **1.0.0** (build **1**).

- Category: `public.app-category.productivity`
- Copyright: Copyright © 2026 Interstellar Observatory, LLC
- `LSUIElement` is YES, so the Dock icon does not flash at launch
- `ITSAppUsesNonExemptEncryption` is NO. The only cryptography is Apple's CryptoKit AES-GCM and the Keychain, used to encrypt clipboard history that stays on this Mac. There is no custom crypto, no third-party crypto library, and no network transfer. That is exempt encryption under Apple's export-compliance rules for OS-provided encryption of local data
- `PrivacyInfo.xcprivacy` declares no tracking and no collected data. The only required-reason API the app calls is UserDefaults (`CA92.1`). It does not read file timestamps, disk space, or boot time

### 9. Archive for the Mac App Store

1. In Xcode, select the Simple Clipboard History scheme and a generic Mac destination (`Any Mac`)
2. Product → Archive
3. Distribute App → App Store Connect → Upload
4. The paid team `UURCK7YHDX` must own the bundle ID
5. In App Store Connect, set the category to Productivity, answer App Privacy as **Data Not Collected**, and point at a privacy policy URL and a support URL (those pages are not in this repo)

Test a sandboxed Release build on a clean user account before you upload. The checklist is at the end of this file.

### 10. Install a local build to Applications

#### Option A: Manual Copy

```bash
# Find the built app
cd ~/Library/Developer/Xcode/DerivedData
APP_PATH=$(find . -name "Simple Clipboard History.app" -path "*/Release/*" | head -n 1)

# Copy to Applications
cp -R "$APP_PATH" /Applications/
```

#### Option B: Create an Archive

This is the "official" way to create a distributable app:

1. **In Xcode**:
   - Menu bar → `Product` → `Archive`
   - Wait for the build to complete
   - The Organizer window will open

2. **Distribute the App**:
   - Select your archive
   - Click "Distribute App"
   - Choose "Copy App"
   - Choose a destination folder
   - Click "Export"

3. **Install**:
   ```bash
   # Copy to Applications
   cp -R ~/Desktop/SimpleClipboardHistory.app /Applications/
   ```

## Troubleshooting

### Build Errors

#### "No signing certificate found"

**Solution**:
- Xcode → Settings → Accounts
- Select your Apple ID
- Click "Manage Certificates"
- Click "+" → "Apple Development"
- Return to project settings and reselect your team

#### "Command line tools not found"

**Solution**:
```bash
# Install command line tools
xcode-select --install
```

#### "Unable to find className=(null)" warning

This is harmless and has been fixed in the code. If you see it:
- Pull the latest code
- Clean build folder: `Command+Shift+K`
- Rebuild

### Runtime Errors

#### App won't launch / crashes immediately

**Solution**:
- Check Console.app for crash logs
- The welcome window should appear on a first launch. Accessibility is not required for basic use
- Try a clean build: `Product` → `Clean Build Folder`

#### Hotkey doesn't work

**Solution**:
- The hotkey does not need Accessibility. Check that another app is not using Shift-Command-V
- Paste Automatically needs Accessibility. Copying an item does not
- Check if another app is using Shift+Command+V
- Restart the app after granting permissions

#### "App is damaged" error

**Solution**:
This happens when code signing fails. Try:
```bash
# Remove quarantine flag
xattr -cr "/Applications/Simple Clipboard History.app"
```

Or rebuild with proper code signing.

## Advanced: Creating a Distributable Build

The sections above are the Mac App Store path. This section is the separate Developer ID path, for a notarized download outside the store. The app stays sandboxed either way. Paste Automatically stays optional and off by default.

For sharing a Developer ID build, notarize the app with Apple.

### 1. Create an App-Specific Password

1. Go to [appleid.apple.com](https://appleid.apple.com)
2. Sign in
3. Security → App-Specific Passwords
4. Generate a new password
5. Save it securely

### 2. Create Keychain Entry

```bash
xcrun notarytool store-credentials "notarytool-password" \
  --apple-id "your-apple-id@email.com" \
  --team-id "YOUR_TEAM_ID" \
  --password "app-specific-password"
```

### 3. Archive and Export

```bash
# Archive
xcodebuild -project "Simple Clipboard History.xcodeproj" \
           -scheme "Simple Clipboard History" \
           -configuration Release \
           -archivePath ./build/SimpleClipboardHistory.xcarchive \
           archive

# Export
xcodebuild -exportArchive \
           -archivePath ./build/SimpleClipboardHistory.xcarchive \
           -exportPath ./build \
           -exportOptionsPlist ExportOptions.plist
```

### 4. Create ExportOptions.plist

Create a file named `ExportOptions.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>teamID</key>
    <string>YOUR_TEAM_ID</string>
</dict>
</plist>
```

### 5. Notarize

```bash
# Zip the app
ditto -c -k --keepParent "./build/Simple Clipboard History.app" "./build/SimpleClipboardHistory.zip"

# Submit for notarization
xcrun notarytool submit "./build/SimpleClipboardHistory.zip" \
  --keychain-profile "notarytool-password" \
  --wait

# Staple the notarization
xcrun stapler staple "./build/Simple Clipboard History.app"
```

### 6. Create DMG (Optional)

```bash
# Install create-dmg (if not already installed)
brew install create-dmg

# Create DMG
create-dmg \
  --volname "Simple Clipboard History" \
  --window-pos 200 120 \
  --window-size 600 400 \
  --icon-size 100 \
  --icon "Simple Clipboard History.app" 175 120 \
  --hide-extension "Simple Clipboard History.app" \
  --app-drop-link 425 120 \
  "SimpleClipboardHistory.dmg" \
  "./build/Simple Clipboard History.app"
```

## Homebrew Distribution (Future)

To distribute via Homebrew:

1. Create a signed, notarized release
2. Upload to GitHub Releases
3. Create a Homebrew cask formula
4. Submit to homebrew-cask repository

Detailed instructions will be added when this becomes available.

## Questions?

- Open an [issue on GitHub](https://github.com/crc64error/simple-clipboard-history/issues)
- Check existing [discussions](https://github.com/crc64error/simple-clipboard-history/discussions)

## Manual test: sandboxed Release build on a clean user account

This environment does not have Xcode, so these steps were not run here. On a Mac, archive or build Release with App Sandbox still enabled, install that build for a user who has never run the app, and check:

1. No Dock icon appears, including during launch. The welcome window is visible and names the menu bar icon.
2. After Continue, macOS shows the clipboard prompt. Always Allow lets new copies show up in history. Always Deny shows "Clipboard access is off — open Settings" in the menu, and that item opens Paste from Other Apps.
3. Shift-Command-V opens history without an Accessibility prompt. Choosing an item copies it, returns to the previous app, and shows "Copied — press ⌘V". ⌘V pastes that text.
4. Paste Automatically is unchecked. Turning it on requests Accessibility. If you deny it, choosing an item still copies and shows the same note.
5. Quit and relaunch. The same history is there. The file is `history.enc` inside the app container, and it is not plaintext. The Keychain item service is `com.xxaix.Simple-Clipboard-History`.
6. A copy from a password manager that sets `org.nspasteboard.ConcealedType`, `TransientType`, or `AutoGeneratedType` does not appear in history.
7. Clear on Screen Lock does nothing when the display sleeps and the session stays unlocked. Control-Command-Q clears history when the item is checked, and it requires authentication again on the next Show History when authentication is enabled.
8. Launch at Login stays off until checked, then the app starts at the next login.
9. About and Help open from the menu. Help does not open a website.

---

**Happy Building! 🛠️**
