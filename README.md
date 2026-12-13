# Target Note 2

Flutter notebook for writing, mathematics, PDF annotation and classroom presentation. Version 2.1.15, Android build 25 and desktop build 23. The desktop source is tagged v2.1.15 and the Android fix is tagged v2.1.15-android. See [လမ်းညွှန်](GUIDE-MM.md) for the Burmese quick start and [the update guide](UPDATER.md) for the release process.

## Install and use

Get the [official downloads](https://github.com/targetmathematics01/target-note-2-downloads) for macOS, Windows and Android. This is a classroom preview. Keep a separate backup of important notebooks. Use File & settings → Check for updates to check for releases. The app checks for a newer version at launch and shows Update or Later. To disable automatic checks, turn off Check at launch and choose Save & check.

Source is published for inspection under the [Target Note 2 Proprietary License](LICENSE). Rebranding, redistribution and selling copies of the covered software require written permission. See [third-party licenses](THIRD_PARTY_NOTICES.md) and [OCR model terms](MODEL-TERMS.md). Use the official download links when sharing the app.

## Storage, search and recovery

Teaching Studio → Storage & backup shows disk use, the last verified backup, and local diagnostics. Auto Backup keeps the latest two changed notebook snapshots outside the app library. On Android 10 and newer the location is Download/Target Note Backups. On desktop it is Documents/Target Note Backups. These editable files include hidden answers. Anyone with folder access can read them. Folder sync software may also copy them. Turn off Auto Backup here to stop new snapshots. Use Open backup to import one. Check that a backup is available before reinstalling. Android 7–9 users should use Back up to folder manually.

Auto Sync keeps a separate link. When a previously linked file disappears from a folder, check the provider first and use Restore to Cloud after confirming the book. A deleted single-file Android document may require a new picker grant. Conflict decisions keep replaced page versions in History on the resolving device. An unreadable local book raises a sync issue during folder scans. Android requests periodic background checks while a link is active. The OS can defer them, especially after force stop or under battery limits. Use Sync now before switching devices.

In Search all pages, draw a sample in the pen dialog to find similar consecutive strokes. Use the scanner button to index visible handwriting in the open book with offline text OCR. Type a keyword after indexing. Reindex after edits. Results depend on handwriting clarity. Index data and diagnostic logs remain in the local library. Logs omit notebook content and exception messages.

## Laser pointer

Choose Laser on the toolbar or in More. Pick violet, blue, green, gold, red or a custom color. A luminous core and colored glow stay the same width on screen at any zoom or pen pressure. Lift to fade the entire beam over 1.4 seconds. Laser marks stay out of saved pages, undo history and page exports.

## Math Stamps, Move and Zoom Lock

Open Math Stamps on the top bar or in File & settings. The gallery includes 12 solids, eight coordinate and plane diagrams, two flat figures and saved stickers. Use Hidden edges or Labels before insertion. Spatial stamps use the active pen ink. Their strokes and text share a group ID, so Move can pick the whole diagram even after reopening the notebook. Earlier versions can display these elements but may discard grouping when saving.

Press V or choose Move and drag a stroke, shape, text box, table, image or stamp. Use Resize for eight handles. Drag any corner to keep the proportions, a side midpoint to change just one dimension, or the separate blue handle to rotate. Move shows alignment guides near page and object edges and centers. Toggle guides in Move or hold Option/Alt for free movement. Locked layers stay protected. The lock beside the zoom percentage keeps the scale across restarts, including on Android. Pan remains available. Unlock to change scale or fit the page.

## Shapes, tables and text

The logo, sidebar toggle and Full Screen shortcut sit together at the far left. Full Screen opens Compact Teaching Mode. Use Exit Full Screen to return. The drawing toolbar starts with Pen, Auto Shape, Curve, Spline, Line, Arrows, Text, Move and Lasso. A pinned Lasso keeps a visible slot on narrow screens. Tap anywhere in a button’s full row height to select it. Light clicks tolerate small movements. Drag a button to rearrange the toolbar. Other buttons move aside during the drag. Drop on More to hide a button, or drop outside to cancel. More → Customize Toolbar lets you pin tools and reset the default order. Drag the Customize Toolbar title to move the panel. Drag the dotted grip to reposition a selection menu. Double-tap either grip to reset its position. Choices persist per device. Tool changes, editing, keyboard transitions and autosave keep the workspace stationary. Pan stops when you release. Wheel scrolling pans once per input. Hold Ctrl or Command while scrolling to zoom.

Choose More → Shapes to draw directly or edit a saved shape. Shift constrains rectangles and ellipses. Polygon, Arc and Sector use a centre and radius. Parabola and Cubic use scaled graph coordinates. Click to place a corner or drag to create a smooth Bézier anchor. Drag either tangent tip to bend both adjacent segments. Shift snaps the tangent direction in 45-degree steps. In Edit shape, Option or Alt lets you adjust a single control independently. Press Enter, choose Done or tap the last point to finish. With at least two points, switching drawing tools, renaming a page or saving also finishes the spline. Only the curve is saved. Click the first point to close. Edit shape exposes anchors, handles, resize corners and rotation. Geometry groups the four measuring tools. More shows tools that do not fit in the window.

Table and Text start transparent and use the current ink. Pick a separate text color, size or alignment on the toolbar. Table formatting applies across the selected table. Drag a corner to resize the table proportionally. Its content scales uniformly, with extra fitting for longer cells. Earlier documents remain readable. Older versions do not preserve new alignment and sizing metadata when re-saving files.

## Data and classroom use

- Use Save, New Notebook and Open Notebook at the top left. Save finishes an in-progress spline with at least two points.
- New notebooks in dark mode start with black paper. Existing notebooks retain their page colors. Dark mode or dark paper offers 11 ink swatches with a default of #00FF00. Use the square beside the swatches for a custom color.
- Fill Frame is the default for new notebooks, new sheets and older landscape boards. In single-page mode it leaves an 8 logical pixel margin on all sides. The sheet follows the available window while keeping drawings and hidden layers at their original coordinates. A resize does not create an undo entry. Manual zoom and pan stay in effect until you use Fit Page.
- Select 16:9 or A4 in Page Size, Template & Background for a fixed size. Choose Fill Frame there to restore automatic sizing. PDF and image backgrounds retain their dimensions. Add New Page keeps the paper color, grid and ink settings.
- Open Compass beside Line or press Cmd/Ctrl + Shift + K. To draw with the compass, drag the pencil or either leg around the fixed needle. Move the needle with the center grip and adjust radius with the double arrow. The circle button commits a full turn. Each gesture is a single undoable vector stroke.
- Dark paper automatically brightens standard ink, including in exported pages. To use exact preset values, turn off Bright ink on dark paper for that page. Use Color to pick a shade or enter a HEX value. Save color keeps up to 12 choices on this device.
- V2 keeps its own library in TargetNoteV2 under Documents on desktop and app-private files on Android. To copy an older notebook into V2, export its .tmnotes file and open it from V2. Keep the original as a backup.
- Saving, Saved and Retry save share a fixed toolbar slot. On small screens tap Retry save in the title area if the last save failed.
- Saves serialize per storage service and use a temporary file, a previous .bak copy, and up to twelve timed versions per notebook. Encoding runs in a background isolate. Recycle Bin restores deleted notebooks under the original ID if available. Version history opens a separate copy. Undo and redo track page IDs within the 60-step history. Receiving a remote edit invalidates changed pages and whole-book snapshots. Each book remembers its last page and viewport on this device.
- Between saves, completed edits append to a local checksummed journal. The app starts a full save after 320 ms of idle time or two seconds of continuous writing, coalescing changes if a save is still running. On restart it checks for complete, newer temporary files and replays matching edits. If the primary and backup are damaged, it opens the most recent readable History entry with the same notebook ID. Check the recovered pages and tap **Save recovered**. If storage is full, keep the notebook open, free some space, then tap **Retry save**. A stroke still in progress or a sudden power loss can still lose data.
- After recovery or a Recycle Bin restore under the original notebook ID, Auto Sync pauses for that notebook. Review the cloud and recovered versions by date and page count. Selecting either keeps the other version in History. Review is required even after saving locally or restarting the app. When no matching file exists, check the drive for a newer copy before selecting **Review backup → Create new sync file**. A later change to either version requires a fresh review.
- In One notebook mode, **Saved locally** identifies a different book that has no active link. **Synced** reports agreement with the selected provider file. Check the drive client for remote upload progress.
- Enable **Sync toolbar, pens and colors** on each device to share those settings through Target-Note-Tools.json. A single-notebook link needs a separately selected folder for settings. The first connection uses the existing cloud settings. Later independent changes merge by category. Simultaneous changes to a category need a choice.
- **Software updates → Roll back to previous version** offers a previous desktop package or a separately signed Android recovery APK. See [update and recovery instructions](UPDATER.md).
- Use the four-square studio button or the File & settings menu. Search across titles, typed text, inserted OCR results and table cells. Set a slash-separated folder path. Bookmark, duplicate, reorder or save a page as a template. Templates include the contents of the page.
- Select Ink, Teacher or Answers before writing. Hidden layers are excluded from PNG, printed pages, PDF, page recording and projection. Editable .tmnotes files and templates retain hidden answers. Send a rendered export if the recipient should not get these layers.
- Pin a page as a zoomable reference, then turn to the working page. The reference is a snapshot. Use Present for a larger canvas. Drag the curtain handle, double-click it to remove, or use the spotlight and floating controls. The optional macOS second display shows rendered page changes. It blanks the page when the curtain is on. Transient drawing cursors and spotlight are local.
- Record pages saves timed PNG frames in Lessons. Microphone narration is opt-in on macOS. Stop the recording to finish it, then use Replay lessons. Long recordings can consume significant space.
- Expand at edges extends paper without a background image when you write near its right or lower edge. Each dimension is limited to 20,000 logical units for new extensions. Raster export caps the longest side at 8192 pixels.
- Graph lab previews up to four real functions with sliders and numerical estimates. Use radians and explicit multiplication for a, b and c. Check intervals for singularities before using numerical areas and slopes. Geometry and 3D solids have live controls. New Graph lab diagrams keep equations and settings with a PNG preview. Double-tap a graph in image editing mode to update in place. Earlier PNGs remain images. Use the original function plotter for editable ink. PDF export combines eligible vector ink with raster content.
- The sidebar displays full-page thumbnails with numbers underneath. Tap the page to open it, hold or right-click for page actions, or double-tap its number to rename. The blue bar indicates the current page. The overview grid also shows the page contents.
- File & settings → Auto Sync remembers one link per device. Choose One notebook → Create sync file on the first device and Link existing file on another. All notebooks syncs editable .tmnotes files in a dedicated folder, including newly added books. Select the same folder on the other computer. The desktop picker supports local paths and folders synced by OneDrive, iCloud Drive, Google Drive or Dropbox. The drive client must be set up separately. Android uses persistent read/write access through the system picker. Provider support for folders varies. Use the single-file option if a provider supports writable files only.
- Auto Sync runs shortly after saving, on launch and resume, and checks every 45 seconds while running. Local saves continue offline. The selected provider handles upload and download. The app retries failed operations. Disconnect stops syncing and keeps files. Deleting an entire notebook stays local. Changes to separate pages merge after the first common sync. If both versions change a page, use Conflict → Review pages to pick the version to keep on both devices. Conflicting titles, folder names or page ordering use the more recent notebook. Folder checks skip unchanged files when timestamps and sizes are available. Sync now requests a complete check, as does the periodic ten-minute refresh. Version history is available for replaced local versions. Keep important independent backups. Back up to folder and manual Sync current notebook are still available.
- Desktop offline OCR uses Page OCR. Android includes offline English and Myanmar text recognition. For LaTeX use the paired desktop LAN service or Gemini. Only enable LAN OCR on a trusted private network since HTTP traffic is unencrypted. The desktop displays a fresh code for the session. Gemini sends the selected content to the configured cloud service when you run it. Remembering the API key is optional and uses Keychain, Android Keystore-backed encryption or Windows DPAPI.

## Development and packaging

Use Flutter 3.41.6 with Dart 3.11.4 or a compatible SDK. Run these commands from the project root.

~~~sh
flutter pub get
python3 scripts/android_ocr_assets.py  # Android builds only
dart analyze lib test
flutter test
~~~

On Apple silicon with macOS 13 or newer, use Xcode Command Line Tools and an accessible local Page OCR runtime. The script defaults to the sibling Page OCR preview folder. You can supply another app path as an argument. The --lite option omits the offline payload.

~~~sh
bash scripts/build_macos_with_ocr.sh --external-formula
bash scripts/package_macos.sh
~~~

The result is dist/Target Note 2.app, a versioned DMG and an optional formula ZIP. Use a fresh TARGET_NOTE_RELEASE_DIR for a new build. The --external-formula option keeps the DMG below GitHub’s per-file size limit. See the download guide for the optional second reader. Omit this flag for a full local bundle. Local builds use an ad hoc signature. For public distribution, review the included model terms, sign all nested executables with appropriate credentials and complete notarization separately.

To build Android, configure the Android SDK and JDK 17 or later. Use bash scripts/build_android.sh. The local signing configuration lives outside the source tree in ../.target-note-signing-v2/signing.properties. TARGET_NOTE_SIGNING can specify an alternative absolute properties path. Required fields are storeFile, storePassword, keyAlias and keyPassword. Resolve relative keystore paths from the properties directory. Keep the credentials private and backed up for future Android updates.

On Windows, use PowerShell to run .\scripts\build_windows_with_ocr.ps1 with Flutter desktop support, Visual Studio C++ tools and the Page OCR Windows payload. Use -PageOcrPayloadPath for a different location. TARGET_NOTE_CERT_SHA1 selects an installed code-signing certificate. TARGET_NOTE_TIMESTAMP_URL is optional. For a portable OCR build, include backend/math_recognition.py and pypdfium2 for the bundled Python runtime. Test Windows packaging and runtime on Windows before distribution. The inherited web scaffold has no supported build for these native features.
