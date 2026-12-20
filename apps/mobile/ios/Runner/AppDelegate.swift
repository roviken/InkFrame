import Flutter
import UIKit

private final class PngExportCoordinator: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private let tempDir: URL
  private let fileName: String
  private var result: FlutterResult?
  private let onFinish: () -> Void

  init(
    tempDir: URL,
    fileName: String,
    result: @escaping FlutterResult,
    onFinish: @escaping () -> Void
  ) {
    self.tempDir = tempDir
    self.fileName = fileName
    self.result = result
    self.onFinish = onFinish
    super.init()
  }

  private func finish(_ response: Any?) {
    guard let callback = result else { return }
    result = nil
    try? FileManager.default.removeItem(at: tempDir)
    callback(response)
    onFinish()
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    let savedName = urls.first?.lastPathComponent ?? fileName
    finish([
      "status": "saved",
      "path": savedName,
      "uri": urls.first?.absoluteString ?? "",
    ])
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(["status": "cancelled"])
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(["status": "cancelled"])
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var activeExport: PngExportCoordinator?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let exportChannel = FlutterMethodChannel(
      name: "inkframe/export",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    exportChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleExportCall(call, result: result)
    }
  }

  private func handleExportCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "savePng" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard activeExport == nil else {
      result(FlutterError(code: "EXPORT_IN_PROGRESS", message: "已有导出任务正在进行", details: nil))
      return
    }
    guard
      let args = call.arguments as? [String: Any],
      let typedData = args["bytes"] as? FlutterStandardTypedData,
      !typedData.data.isEmpty
    else {
      result(FlutterError(code: "INVALID_ARGS", message: "PNG 数据为空，无法导出", details: nil))
      return
    }

    let rawName = (args["fileName"] as? String) ?? ""
    let fileName = sanitizeFileName(rawName)

    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("inkframe_export_\(UUID().uuidString)", isDirectory: true)
    let tempURL = tempDir.appendingPathComponent(fileName)

    do {
      try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
      try typedData.data.write(to: tempURL, options: .atomic)
    } catch {
      try? FileManager.default.removeItem(at: tempDir)
      result(FlutterError(code: "EXPORT_FAILED", message: error.localizedDescription, details: nil))
      return
    }

    guard let presenter = topViewController() else {
      try? FileManager.default.removeItem(at: tempDir)
      result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "当前界面不可用，无法打开保存对话框", details: nil))
      return
    }

    let coordinator = PngExportCoordinator(
      tempDir: tempDir,
      fileName: fileName,
      result: result,
      onFinish: { [weak self] in
        self?.activeExport = nil
      }
    )

    let picker = UIDocumentPickerViewController(forExporting: [tempURL], asCopy: true)
    picker.shouldShowFileExtensions = true
    picker.delegate = coordinator
    picker.presentationController?.delegate = coordinator

    activeExport = coordinator
    presenter.present(picker, animated: true, completion: nil)
  }

  private func topViewController() -> UIViewController? {
    let windowScene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
      ?? UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .first
    let root = windowScene?.windows.first { $0.isKeyWindow }?.rootViewController
      ?? windowScene?.windows.first?.rootViewController
      ?? window?.rootViewController
    var top = root
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  private func sanitizeFileName(_ raw: String) -> String {
    let leaf = (raw.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
    let invalid = CharacterSet(charactersIn: "<>:\"/\\|?*")
      .union(.controlCharacters)
    let cleaned = leaf
      .components(separatedBy: invalid)
      .joined(separator: "_")
      .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    if cleaned.isEmpty || cleaned.lowercased() == ".png" || cleaned == ".." {
      return "inkframe_export.png"
    }
    return cleaned.lowercased().hasSuffix(".png") ? cleaned : "\(cleaned).png"
  }
}
