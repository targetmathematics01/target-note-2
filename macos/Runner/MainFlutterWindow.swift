import AVFoundation
import Cocoa
import Security
import FlutterMacOS
import PDFKit
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow {
  private var didSetupFlutter = false
  var appMenuChannel: FlutterMethodChannel?

  private var requestingSave = false
  func afterSave(_ action: @escaping () -> Void) {
    guard !requestingSave else {return}
    guard let channel = appMenuChannel else {action();return}
    requestingSave = true
    channel.invokeMethod("prepareClose", arguments:nil) { [weak self] value in
      self?.requestingSave = false
      if value as? Bool == true || value == nil {action()}
      else {self?.makeKeyAndOrderFront(nil);NSSound.beep()}
    }
  }
  override func performClose(_ sender: Any?) {
    afterSave { [weak self] in self?.close() }
  }

  func setupFlutterContent() {
    guard !didSetupFlutter else { return }
    didSetupFlutter = true
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.title = "Target Note 2"
    self.minSize = NSSize(width: 820, height: 600)
    self.registerForDraggedTypes([.fileURL, .png, .tiff])

    RegisterGeneratedPlugins(registry: flutterViewController)
    PlatformFilesChannel.register(with: flutterViewController.engine.binaryMessenger, window: self)
    self.appMenuChannel = FlutterMethodChannel(
      name: "target_note/app_menu",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
  }

  @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    let pb = sender.draggingPasteboard
    if pb.canReadObject(forClasses: [NSURL.self], options: nil) ||
       pb.data(forType: .png) != nil ||
       pb.data(forType: .tiff) != nil {
      return .copy
    }
    return []
  }

  @objc func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let pb = sender.draggingPasteboard
    if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
       !urls.isEmpty {
      let paths = urls.map { $0.path }
      appMenuChannel?.invokeMethod("onFilesDropped", arguments: paths)
      return true
    }
    if let png = pb.data(forType: .png) {
      appMenuChannel?.invokeMethod("onImageBytesDropped", arguments: FlutterStandardTypedData(bytes: png))
      return true
    }
    if let tiff = pb.data(forType: .tiff),
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
      appMenuChannel?.invokeMethod("onImageBytesDropped", arguments: FlutterStandardTypedData(bytes: png))
      return true
    }
    return false
  }

  override func awakeFromNib() {
    setupFlutterContent()
    super.awakeFromNib()
  }
}

/// Native file dialogs + PDFKit rasteriser for `target_note/platform_files`.
enum PlatformFilesChannel {
  static func register(with messenger: FlutterBinaryMessenger, window: NSWindow) {
    var didEnterFullscreen=false
    var projector:NSWindow?
    var microphone:AVAudioRecorder?
    var player:AVAudioPlayer?
    let channel = FlutterMethodChannel(name: "target_note/platform_files", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "pickSyncLocation":
        let mode = args["mode"] as? String
        let panel: NSSavePanel
        if mode == "create" {
          panel = NSSavePanel()
          panel.nameFieldStringValue = args["name"] as? String ?? "Notebook.tmnotes"
        } else {
          let picker = NSOpenPanel()
          picker.canChooseDirectories = mode == "folder"
          picker.canChooseFiles = mode != "folder"
          picker.allowsMultipleSelection = false
          panel = picker
        }
        if let start = args["start"] as? String {
          panel.directoryURL = URL(fileURLWithPath: start, isDirectory: true)
        }
        panel.canCreateDirectories = true
        if mode != "folder", let type = UTType(filenameExtension: "tmnotes") {
          panel.allowedContentTypes = [type]
        }
        panel.beginSheetModal(for: window) { response in
          guard response == .OK, let url = panel.url else { result(nil); return }
          result(["path": url.path, "name": url.lastPathComponent])
        }
      case "pickBackupFolder":
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true
        panel.canChooseFiles=false
        panel.canCreateDirectories=true
        result(panel.runModal() == .OK ? panel.url?.path : nil)
      case "presentation":
        let enter = call.arguments as? Bool == true
        if enter && !window.styleMask.contains(.fullScreen) {
          didEnterFullscreen=true
          window.toggleFullScreen(nil)
        }
        if !enter && didEnterFullscreen && window.styleMask.contains(.fullScreen) {window.toggleFullScreen(nil)}
        if !enter {didEnterFullscreen=false}
        result(nil)
      case "startSlides":
        guard let screen=NSScreen.screens.first(where:{$0 != window.screen}) else {result(false);return}
        let display=NSWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
        display.isReleasedWhenClosed=false
        display.level = .floating
        display.backgroundColor = .black
        display.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        let view=NSImageView(frame:NSRect(origin:.zero,size:screen.frame.size))
        view.imageScaling = .scaleProportionallyUpOrDown
        display.contentView=view
        display.orderFrontRegardless()
        projector=display
        result(true)
      case "showSlide":
        if let data=call.arguments as? FlutterStandardTypedData {
          (projector?.contentView as? NSImageView)?.image=NSImage(data:data.data)
        }
        result(nil)
      case "stopSlides":
        projector?.orderOut(nil)
        projector=nil
        result(nil)
      case "recordAudio":
        guard let path=call.arguments as? String else {result(FlutterMethodNotImplemented);return}
        AVCaptureDevice.requestAccess(for:.audio) { granted in
          DispatchQueue.main.async {
            guard granted else {result(FlutterError(code:"mic",message:"Microphone access denied.",details:nil));return}
            do {
              microphone=try AVAudioRecorder(url:URL(fileURLWithPath:path),settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:44100,AVNumberOfChannelsKey:1])
              guard microphone?.record()==true else {throw CocoaError(.fileWriteUnknown)}
              result(nil)
            } catch {result(FlutterError(code:"mic",message:error.localizedDescription,details:nil))}
          }
        }
      case "playAudio":
        if let path=call.arguments as? String {
          player=try? AVAudioPlayer(contentsOf:URL(fileURLWithPath:path))
          player?.play()
        }
        result(nil)
      case "stopAudio":
        microphone?.stop()
        microphone=nil
        player?.stop()
        player=nil
        result(nil)
      case "getDocumentsPath":
        let path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path
        result(path)
      case "getClipboardImage":
        let pb = NSPasteboard.general
        if let pngData = pb.data(forType: .png) {
          result(FlutterStandardTypedData(bytes: pngData))
          return
        }
        if let tiffData = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           let png = rep.representation(using: .png, properties: [:]) {
          result(FlutterStandardTypedData(bytes: png))
          return
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let first = urls.first,
           let img = NSImage(contentsOf: first),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
          result(FlutterStandardTypedData(bytes: png))
          return
        }
        result(nil)
      case "pickFile":
        let exts = args["extensions"] as? [String] ?? ["png", "jpg", "pdf"]
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = exts.compactMap { UTType(filenameExtension: $0) }
        panel.beginSheetModal(for: window) { response in
          guard response == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else {
            result(nil); return
          }
          result([
            "name": url.lastPathComponent,
            "path": url.path,
            "bytes": FlutterStandardTypedData(bytes: data),
          ])
        }
      case "saveFile":
        let name = args["name"] as? String ?? "note.tmnotes"
        guard let bytes = args["bytes"] as? FlutterStandardTypedData else {
          result(FlutterError(code: "args", message: "Missing bytes", details: nil)); return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        let ext = (name as NSString).pathExtension.lowercased()
        if !ext.isEmpty, let ut = UTType(filenameExtension: ext) {
          panel.allowedContentTypes = [ut]
        }
        panel.beginSheetModal(for: window) { response in
          guard response == .OK, let url = panel.url else { result(nil); return }
          do {
            try bytes.data.write(to: url, options: .atomic)
            result(url.path)
          } catch {
            result(FlutterError(code: "io", message: error.localizedDescription, details: nil))
          }
        }
      case "printPdf":
        guard let bytes = args["bytes"] as? FlutterStandardTypedData,
              let doc = PDFDocument(data: bytes.data) else {
          result(FlutterError(code: "pdf", message: "Unable to print PDF", details: nil)); return
        }
        let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo.shared
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .fit
        if let op = doc.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true) {
          op.showsPrintPanel = true
          op.showsProgressPanel = true
          op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        }
        result(true)
      case "getOcrKey", "setOcrKey":
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
          kSecAttrService as String:"com.targetmathematics.targetNote.v2",
          kSecAttrAccount as String:"Gemini"]
        if call.method=="getOcrKey" {
          var read=query
          read[kSecReturnData as String]=true
          var item:CFTypeRef?
          let status=SecItemCopyMatching(read as CFDictionary,&item)
          if status==errSecItemNotFound {result("");return}
          if status==errSecSuccess, let data=item as? Data {result(String(data:data,encoding:.utf8));return}
          result(FlutterError(code:"keychain",message:"Keychain unavailable",details:nil));return
        }
        let secret=args["value"] as? String ?? ""
        var status:OSStatus
        if secret.isEmpty {status=SecItemDelete(query as CFDictionary)}
        else {
          let change=[kSecValueData as String:Data(secret.utf8)]
          status=SecItemUpdate(query as CFDictionary,change as CFDictionary)
          if status==errSecItemNotFound {status=SecItemAdd(query.merging(change){_,new in new} as CFDictionary,nil)}
        }
        if status==errSecSuccess || (secret.isEmpty && status==errSecItemNotFound) {result(true)}
        else {result(FlutterError(code:"keychain",message:"Keychain did not save the key",details:nil))}
      case "pdfCount":
        guard let bytes = args["bytes"] as? FlutterStandardTypedData, let doc = PDFDocument(data: bytes.data) else {
          result(FlutterError(code:"pdf", message:"Cannot read PDF", details:nil));return
        }
        result(doc.pageCount)
      case "renderPdf":
        guard let bytes = args["bytes"] as? FlutterStandardTypedData,
              let doc = PDFDocument(data: bytes.data) else {
          result(FlutterError(code: "pdf", message: "Unable to open PDF", details: nil)); return
        }
        let start = max(0, args["startPage"] as? Int ?? 0)
        let maxPages = args["maxPages"] as? Int ?? 60
        let width = CGFloat(args["width"] as? Double ?? 1800)
        DispatchQueue.global(qos: .userInitiated).async {
          var pages: [FlutterStandardTypedData] = []
          for i in min(start,doc.pageCount)..<min(doc.pageCount, start+maxPages) {
            guard let page = doc.page(at: i) else { continue }
            let box = page.bounds(for: .mediaBox)
            guard box.width>0, box.height>0 else { continue }
            let scale = min(width / box.width, 4096 / box.height)
            let size = NSSize(width: max(1,box.width * scale), height: max(1,box.height * scale))
            guard let rep = NSBitmapImageRep(
              bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            let cg = ctx.cgContext
            cg.setFillColor(NSColor.white.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            cg.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: cg)
            if let png = rep.representation(using: .png, properties: [:]) {
              pages.append(FlutterStandardTypedData(bytes: png))
            }
          }
          DispatchQueue.main.async { result(pages) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
