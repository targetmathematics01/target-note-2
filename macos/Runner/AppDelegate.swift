import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var programmaticWindow: MainFlutterWindow?
  private var menuChannel: FlutterMethodChannel?
  private var pendingOpenPaths: [String] = []

  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    if self.mainFlutterWindow == nil {
      let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1360, height: 880)
      let width = min(1380.0, screenFrame.width * 0.92)
      let height = min(900.0, screenFrame.height * 0.92)
      let rect = NSRect(
        x: screenFrame.origin.x + (screenFrame.width - width) * 0.5,
        y: screenFrame.origin.y + (screenFrame.height - height) * 0.5,
        width: width,
        height: height
      )
      let win = MainFlutterWindow(
        contentRect: rect,
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
      )
      win.setupFlutterContent()
      self.mainFlutterWindow = win
      self.programmaticWindow = win
      self.menuChannel = win.appMenuChannel
      self.menuChannel?.setMethodCallHandler { [weak self] call, result in
        if call.method == "consumeInitialOpenFiles" {
          let files = self?.pendingOpenPaths ?? []
          self?.pendingOpenPaths.removeAll()
          result(files)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
      setupCompleteDesktopMenu()
      NSApp.setActivationPolicy(.regular)
      win.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
    }
    super.applicationDidFinishLaunching(notification)
  }

  @objc private func quitAfterSave(_ sender: Any?) {
    if let win = programmaticWindow {win.afterSave {NSApp.terminate(nil)}}
    else {NSApp.terminate(nil)}
  }

  @objc private func dispatchMenuCommand(_ sender: NSMenuItem) {
    guard let cmd = sender.representedObject as? String else { return }
    menuChannel?.invokeMethod("onMenuAction", arguments: cmd)
  }

  private func cmdItem(
    _ title: String,
    id: String,
    key: String = "",
    mods: NSEvent.ModifierFlags = [.command]
  ) -> NSMenuItem {
    let item = NSMenuItem(
      title: title,
      action: #selector(dispatchMenuCommand(_:)),
      keyEquivalent: key
    )
    if !key.isEmpty {
      item.keyEquivalentModifierMask = mods
    }
    item.target = self
    item.representedObject = id
    return item
  }

  private func setupCompleteDesktopMenu() {
    let mainMenu = NSMenu()

    // 1. Application Menu ("Target Note")
    let appMenuItem = NSMenuItem()
    mainMenu.addItem(appMenuItem)
    let appMenu = NSMenu(title: "Target Note")
    appMenu.addItem(
      withTitle: "About Target Note 2",
      action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
      keyEquivalent: ""
    )
    appMenu.addItem(.separator())
    appMenu.addItem(cmdItem("Check for Updates…", id: "updates", key: ""))
    appMenu.addItem(cmdItem("OCR & Bridge Settings...", id: "ocr_dialog", key: ","))
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "Hide Target Note 2",
      action: #selector(NSApplication.hide(_:)),
      keyEquivalent: "h"
    )
    let hideOthers = NSMenuItem(
      title: "Hide Others",
      action: #selector(NSApplication.hideOtherApplications(_:)),
      keyEquivalent: "h"
    )
    hideOthers.keyEquivalentModifierMask = [.command, .option]
    appMenu.addItem(hideOthers)
    appMenu.addItem(
      withTitle: "Show All",
      action: #selector(NSApplication.unhideAllApplications(_:)),
      keyEquivalent: ""
    )
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "Quit Target Note 2",
      action: #selector(quitAfterSave(_:)),
      keyEquivalent: "q"
    ).target = self
    appMenuItem.submenu = appMenu

    // 2. File Menu
    let fileMenuItem = NSMenuItem()
    mainMenu.addItem(fileMenuItem)
    let fileMenu = NSMenu(title: "File")
    fileMenu.addItem(cmdItem("New Notebook", id: "file_new_notebook", key: "n"))
    fileMenu.addItem(
      cmdItem("New Page", id: "file_new_page", key: "n", mods: [.command, .shift])
    )
    fileMenu.addItem(cmdItem("Open Notebook (.tmnotes)...", id: "file_open_notebook", key: "o"))
    fileMenu.addItem(
      cmdItem("Import PDF or Image Background...", id: "file_import_pdf", key: "i")
    )
    fileMenu.addItem(cmdItem("Manage Saved Notebooks...", id: "file_manage_notebooks"))
    fileMenu.addItem(.separator())
    fileMenu.addItem(cmdItem("Save", id: "file_save_now", key: "s"))
    fileMenu.addItem(
      cmdItem("Save Notebook As (.tmnotes)...", id: "file_export_tmnotes", key: "s", mods: [.command, .shift])
    )
    fileMenu.addItem(.separator())
    fileMenu.addItem(
      cmdItem("Export Full Notebook as PDF...", id: "file_export_pdf", key: "e")
    )
    fileMenu.addItem(
      cmdItem("Export Current Page as PNG...", id: "file_export_png", key: "e", mods: [.command, .shift])
    )
    fileMenu.addItem(.separator())
    fileMenu.addItem(cmdItem("Print Notebook...", id: "file_print", key: "p"))
    fileMenu.addItem(.separator())
    fileMenu.addItem(
      withTitle: "Close Window",
      action: #selector(NSWindow.performClose(_:)),
      keyEquivalent: "w"
    )
    fileMenuItem.submenu = fileMenu

    // 3. Edit Menu
    let editMenuItem = NSMenuItem()
    mainMenu.addItem(editMenuItem)
    let editMenu = NSMenu(title: "Edit")
    editMenu.addItem(cmdItem("Undo", id: "edit_undo", key: "z"))
    editMenu.addItem(
      cmdItem("Redo", id: "edit_redo", key: "z", mods: [.command, .shift])
    )
    editMenu.addItem(.separator())
    editMenu.addItem(cmdItem("Cut", id: "smart_cut", key: "x"))
    editMenu.addItem(cmdItem("Copy", id: "smart_copy", key: "c"))
    editMenu.addItem(cmdItem("Paste (Text / Selection / Screenshot)", id: "smart_paste", key: "v"))
    editMenu.addItem(
      withTitle: "Select All",
      action: #selector(NSText.selectAll(_:)),
      keyEquivalent: "a"
    )
    editMenu.addItem(.separator())
    editMenu.addItem(cmdItem("Duplicate Current Page", id: "edit_duplicate_page", key: "d"))
    editMenu.addItem(cmdItem("Delete Active Selection", id: "edit_delete_selection"))
    editMenu.addItem(.separator())
    editMenu.addItem(cmdItem("Clear Page PDF / Image Background", id: "edit_clear_bg"))
    editMenu.addItem(cmdItem("Clear All Content on Current Page", id: "edit_clear_page"))
    editMenuItem.submenu = editMenu

    // 4. Insert Menu
    let insertMenuItem = NSMenuItem()
    mainMenu.addItem(insertMenuItem)
    let insertMenu = NSMenu(title: "Insert")
    insertMenu.addItem(cmdItem("Text / LaTeX Math Box", id: "insert_textbox", key: "t"))
    insertMenu.addItem(cmdItem("Table (3×3)", id: "insert_table"))
    insertMenu.addItem(cmdItem("Image / Diagram File...", id: "insert_image"))
    insertMenu.addItem(.separator())
    insertMenu.addItem(cmdItem("4-Quadrant Coordinate Axes (x-y)", id: "insert_axes_4q"))
    insertMenu.addItem(cmdItem("1st-Quadrant Axes (x ≥ 0, y ≥ 0)", id: "insert_axes_1q"))
    insertMenu.addItem(cmdItem("Number Line (x)", id: "insert_axes_num"))
    insertMenu.addItem(
      cmdItem("Plot Function Curve y = f(x)...", id: "insert_plot_fx", key: "p", mods: [.command, .shift])
    )
    insertMenu.addItem(.separator())
    insertMenu.addItem(
      cmdItem("Recognize Handwriting (Math / Text OCR)...", id: "ocr_dialog", key: "r", mods: [.command, .shift])
    )
    insertMenuItem.submenu = insertMenu

    // 5. Tools Menu
    let toolsMenuItem = NSMenuItem()
    mainMenu.addItem(toolsMenuItem)
    let toolsMenu = NSMenu(title: "Tools")
    toolsMenu.addItem(cmdItem("Pen Tool", id: "tool_pen", key: "1"))
    toolsMenu.addItem(cmdItem("Highlighter Tool", id: "tool_highlighter", key: "2"))
    toolsMenu.addItem(cmdItem("Trace Smooth Curve Tool", id: "tool_curve", key: "3"))
    toolsMenu.addItem(cmdItem("Straight Line Tool", id: "tool_line", key: "4"))
    toolsMenu.addItem(cmdItem("Shapes", id: "tool_shapes"))
    toolsMenu.addItem(cmdItem("Auto-Shape Tool", id: "tool_autoshape", key: "5"))
    toolsMenu.addItem(cmdItem("Eraser Tool", id: "tool_eraser", key: "6"))
    toolsMenu.addItem(cmdItem("Lasso Selection Tool", id: "tool_lasso", key: "7"))
    toolsMenu.addItem(cmdItem("Laser Pointer Tool", id: "tool_laser", key: "8"))
    toolsMenu.addItem(cmdItem("Pan / Select Tool", id: "tool_pan", key: "9"))
    toolsMenu.addItem(.separator())
    toolsMenu.addItem(cmdItem("Toggle 30 cm Straight Ruler", id: "geo_ruler"))
    toolsMenu.addItem(cmdItem("Toggle Protractor", id: "geo_protractor"))
    toolsMenu.addItem(cmdItem("Toggle 45° Set Square", id: "geo_sq45"))
    toolsMenu.addItem(cmdItem("Toggle 30°-60° Set Square", id: "geo_sq3060"))
    toolsMenu.addItem(cmdItem("Toggle Compass", id: "geo_compass"))
    toolsMenu.addItem(.separator())
    toolsMenu.addItem(cmdItem("Toggle Stylus-Only Palm Rejection", id: "toggle_palm"))
    toolsMenu.addItem(.separator())
    toolsMenu.addItem(cmdItem("Customize Toolbar…", id: "customize_toolbar"))
    toolsMenuItem.submenu = toolsMenu

    // 6. View Menu
    let viewMenuItem = NSMenuItem()
    mainMenu.addItem(viewMenuItem)
    let viewMenu = NSMenu(title: "View")
    viewMenu.addItem(cmdItem("Zoom In", id: "view_zoom_in", key: "="))
    viewMenu.addItem(cmdItem("Zoom Out", id: "view_zoom_out", key: "-"))
    viewMenu.addItem(cmdItem("Actual Size (100%)", id: "view_zoom_100", key: "1", mods: [.command, .option]))
    viewMenu.addItem(cmdItem("Fit Page", id: "view_fit_page", key: "0"))
    viewMenu.addItem(cmdItem("Fit Width", id: "view_fit_width"))
    viewMenu.addItem(cmdItem("Fill Frame", id: "view_fill_frame"))
    viewMenu.addItem(.separator())
    viewMenu.addItem(cmdItem("Page Size, Template & Background...", id: "view_template_dialog"))
    viewMenu.addItem(
      cmdItem("Switch Portrait ⇄ Landscape", id: "view_toggle_orientation", key: "l", mods: [.command, .shift])
    )
    viewMenu.addItem(cmdItem("Toggle Single Page / Continuous Scroll", id: "view_toggle_scroll"))
    viewMenu.addItem(
      cmdItem("Pages Thumbnail Grid Overview...", id: "view_pages_grid", key: "g", mods: [.command, .shift])
    )
    viewMenu.addItem(cmdItem("Toggle Pages Sidebar", id: "view_toggle_sidebar"))
    viewMenu.addItem(
      cmdItem("Compact Teaching Mode", id: "view_compact_mode", key: "t", mods: [.command, .option])
    )
    viewMenu.addItem(.separator())
    let fullScreenItem = NSMenuItem(
      title: "Toggle Full Screen",
      action: #selector(NSWindow.toggleFullScreen(_:)),
      keyEquivalent: "f"
    )
    fullScreenItem.keyEquivalentModifierMask = [.command, .control]
    viewMenu.addItem(fullScreenItem)
    viewMenuItem.submenu = viewMenu

    // 7. Window Menu
    let windowMenuItem = NSMenuItem()
    mainMenu.addItem(windowMenuItem)
    let windowMenu = NSMenu(title: "Window")
    windowMenu.addItem(
      withTitle: "Minimize",
      action: #selector(NSWindow.performMiniaturize(_:)),
      keyEquivalent: "m"
    )
    windowMenu.addItem(
      withTitle: "Zoom Window",
      action: #selector(NSWindow.performZoom(_:)),
      keyEquivalent: ""
    )
    windowMenu.addItem(.separator())
    windowMenu.addItem(
      withTitle: "Bring All to Front",
      action: #selector(NSApplication.arrangeInFront(_:)),
      keyEquivalent: ""
    )
    windowMenuItem.submenu = windowMenu
    NSApp.windowsMenu = windowMenu

    // 8. Help Menu
    let helpMenuItem = NSMenuItem()
    mainMenu.addItem(helpMenuItem)
    let helpMenu = NSMenu(title: "Help")
    helpMenu.addItem(
      cmdItem("Target Note Guide & Keyboard Shortcuts...", id: "help_shortcuts", key: "/")
    )
    helpMenuItem.submenu = helpMenu
    NSApp.helpMenu = helpMenu

    NSApp.mainMenu = mainMenu
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    let paths = urls.filter { $0.isFileURL }.map { $0.path }
    guard !paths.isEmpty else { return }
    if let channel = self.menuChannel {
      channel.invokeMethod("onFilesDropped", arguments: paths)
    } else {
      pendingOpenPaths.append(contentsOf: paths)
    }
  }

  override func applicationWillTerminate(_ notification: Notification) {
    menuChannel?.invokeMethod("onMenuAction", arguments: "file_save_now")
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
