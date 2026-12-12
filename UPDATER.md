# Preparing a Target Note 2 update

Official builds use [the public feed](https://raw.githubusercontent.com/targetmathematics01/target-note-2-downloads/main/update.json). Checks run at launch by default. When a newer build is available, Update opens its details and Later dismisses the message for this session. Turn off Check at launch and press Save & check to keep only manual checks. Use File & settings → Check for updates… or the application menu on macOS. Save & check stores the supplied URL. Check at launch is optional. Clearing the URL and saving disables checks. An available release adds a badge to the menu.

## Release steps for the maintainer

1. Increment the numeric build and set the release version in pubspec.yaml and the constants in lib/data/services/update_service.dart. Keep both values synchronized. The current build is 16. An update must use a larger integer.
2. To preconfigure a feed for new installations, set TARGET_NOTE_UPDATE_URL to the trusted HTTPS URL of update.json before invoking the build scripts. Never include credentials in this URL. A saved custom URL or explicit opt-out takes priority. Empty placeholders from builds before 16 migrate once to the official feed.
3. Build, sign and test the final packages. Keep the existing Android app ID and keystore. macOS public distribution needs an appropriate Developer ID and notarization. Build and test Windows separately.
4. Place the final installers in dist and generate the manifest with the actual filenames. This example reproduces the current local manifest.

~~~sh
python3 scripts/release_manifest.py \
  --macos dist/Target-Note-2.1.11-16-arm64.dmg \
  --android dist/Target-Note-2.1.11-16-Android.apk \
  --windows dist/Target-Note-2.1.11-16-Windows-x64.zip \
  --base-url https://github.com/targetmathematics01/target-note-2-downloads/releases/download/v2.1.11/ \
  --notes "Full Screen beside the sidebar switch, movable toolbar editor and selection menus, Lasso on the main toolbar, stable paper and zoom, eight resize handles, proportional corners, clear rotation controls, Move alignment guides and page-level Auto Sync with conflict review."
~~~

5. Windows accepts an MSI, EXE or ZIP file next to update.json. Include all supported platforms in one command. The script writes dist/update.json locally and reads each package in chunks to compute SHA-256. It never uploads files.
6. For a public release use a publisher-controlled HTTPS host. Upload the final, versioned installers first. Publish the matching manifest last. Verify the files at the public URLs on a test machine before announcing the release. Avoid reusing an old package filename where the host caches assets.

## Verification and installation

The client checks the app identifier target-note-v2, platform, build, file type, HTTPS redirects and SHA-256. The server is the trust boundary because it supplies both the package and the checksum. Keep the feed under publisher control. No independent manifest signing key is configured.

Checks are limited to a 128 KiB manifest and packages up to 8 GiB. The installer is downloaded only after a click. Incomplete or mismatched downloads are discarded. Open installer saves the notebook and verifies the file a second time. Android checks the package ID, version and signing certificate before invoking the OS installer. On macOS and Windows the OS opens the verified installer or archive. Installation remains an explicit user action. No installer runs silently. Offline update checks do not block the editor.

The project contains no server credentials or private endpoints. Use a manifest with a higher build number to offer an update.
