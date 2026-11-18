import Flutter
import PDFKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PdfTrimPlugin") {
      PdfTrimPlugin.register(messenger: registrar.messenger())
    }
  }
}

private enum PdfTrimPlugin {
  static let channelName = "litang/pdf_trim"
  static let queue = DispatchQueue(label: "com.example.project_usst.pdf_trim", qos: .userInitiated)

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "inspect":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String, !path.isEmpty else {
          result(FlutterError(code: "invalid_args", message: "缺少 path", details: nil))
          return
        }
        queue.async {
          let payload = inspectPdf(path: path)
          DispatchQueue.main.async {
            if let payload {
              result(payload)
            } else {
              result(FlutterError(code: "pdf_inspect_failed", message: "PDF 打开失败", details: nil))
            }
          }
        }

      case "scanPageHeadings":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String, !path.isEmpty else {
          result(FlutterError(code: "invalid_args", message: "缺少 path", details: nil))
          return
        }
        queue.async {
          let payload = scanPageHeadings(path: path)
          DispatchQueue.main.async {
            if let payload {
              result(payload)
            } else {
              result(FlutterError(code: "pdf_scan_failed", message: "PDF 文本扫描失败", details: nil))
            }
          }
        }

      case "extractPages":
        guard let args = call.arguments as? [String: Any],
              let inputs = args["inputs"] as? [[String: Any]], !inputs.isEmpty,
              let outputPath = args["outputPath"] as? String, !outputPath.isEmpty else {
          result(FlutterError(code: "invalid_args", message: "缺少 inputs 或 outputPath", details: nil))
          return
        }
        queue.async {
          let pageCount = extractPages(inputs: inputs, outputPath: outputPath)
          DispatchQueue.main.async {
            if let pageCount {
              result(["outputPath": outputPath, "pageCount": pageCount])
            } else {
              result(FlutterError(code: "pdf_extract_failed", message: "PDF 裁切失败", details: nil))
            }
          }
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func inspectPdf(path: String) -> [String: Any]? {
    let url = URL(fileURLWithPath: path)
    guard let doc = PDFDocument(url: url) else { return nil }
    var outlines: [[String: Any]] = []
    if let root = doc.outlineRoot {
      for i in 0..<root.numberOfChildren {
        if let child = root.child(at: i) {
          collectOutlines(doc: doc, item: child, level: 0, out: &outlines)
        }
      }
    }
    return [
      "pageCount": doc.pageCount,
      "outlines": outlines,
    ]
  }

  private static func scanPageHeadings(path: String) -> [[String: Any]]? {
    let url = URL(fileURLWithPath: path)
    guard let doc = PDFDocument(url: url) else { return nil }
    var result: [[String: Any]] = []
    for index in 0..<doc.pageCount {
      guard let text = doc.page(at: index)?.string else { continue }
      let lines = text
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .prefix(8)
      if !lines.isEmpty {
        result.append([
          "page": index + 1,
          "lines": Array(lines),
        ])
      }
    }
    return result
  }

  private static func collectOutlines(
    doc: PDFDocument,
    item: PDFOutline,
    level: Int,
    out: inout [[String: Any]]
  ) {
    let title = (item.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if !title.isEmpty, let page = item.destination?.page {
      let idx = doc.index(for: page)
      if idx != NSNotFound {
        out.append([
          "title": title,
          "page": idx + 1,
          "level": level,
        ])
      }
    }
    for i in 0..<item.numberOfChildren {
      if let child = item.child(at: i) {
        collectOutlines(doc: doc, item: child, level: level + 1, out: &out)
      }
    }
  }

  private static func extractPages(inputs: [[String: Any]], outputPath: String) -> Int? {
    let outUrl = URL(fileURLWithPath: outputPath)
    let dir = outUrl.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let tempUrl = URL(fileURLWithPath: "\(outputPath).part")
    try? FileManager.default.removeItem(at: tempUrl)

    let outDoc = PDFDocument()
    for input in inputs {
      guard let srcPath = input["path"] as? String,
            let ranges = input["ranges"] as? [[Int]],
            let srcDoc = PDFDocument(url: URL(fileURLWithPath: srcPath)) else {
        continue
      }
      let total = srcDoc.pageCount
      guard total > 0 else { continue }
      for range in ranges where range.count >= 2 {
        let start = max(1, min(range[0], total))
        let end = max(start, min(range[1], total))
        for pageNum in start...end {
          if let page = srcDoc.page(at: pageNum - 1) {
            outDoc.insert(page, at: outDoc.pageCount)
          }
        }
      }
    }
    guard outDoc.pageCount > 0, outDoc.write(to: tempUrl) else {
      try? FileManager.default.removeItem(at: tempUrl)
      return nil
    }
    try? FileManager.default.removeItem(at: outUrl)
    do {
      try FileManager.default.moveItem(at: tempUrl, to: outUrl)
      return outDoc.pageCount
    } catch {
      try? FileManager.default.removeItem(at: tempUrl)
      return nil
    }
  }
}
