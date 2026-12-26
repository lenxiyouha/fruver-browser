import UIKit
import Flutter
import UniformTypeIdentifiers

@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  var pickerDelegate: CertificatePickerDelegate?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "com.fruver.sidefruver/launcher",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return }
        if call.method == "openUrl", let arg = call.arguments as? [String: Any],
           let urlStr = arg["url"] as? String, let url = URL(string: urlStr) {
          DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:]) { ok in
              result(ok)
            }
          }
        } else if call.method == "copyText", let arg = call.arguments as? [String: Any],
                  let text = arg["text"] as? String {
          UIPasteboard.general.string = text
          result(true)
        } else if call.method == "pickCertificate" {
          // 让用户从「文件」中选择 .p12 / .pfx 签名证书，返回 Base64
          let picker: UIDocumentPickerViewController
          if #available(iOS 14.0, *) {
            let types: [UTType] = [UTType(filenameExtension: "p12"), UTType(filenameExtension: "pfx")]
              .compactMap { $0 }
            picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
          } else {
            picker = UIDocumentPickerViewController(documentTypes: ["com.apple.pkcs12"], in: .import)
          }
          picker.allowsMultipleSelection = false
          self.pickerDelegate = CertificatePickerDelegate(result: result)
          picker.delegate = self.pickerDelegate
          DispatchQueue.main.async {
            controller.present(picker, animated: true)
          }
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

/// UIDocumentPicker 回调：读取所选证书文件并转 Base64
class CertificatePickerDelegate: NSObject, UIDocumentPickerDelegate {
  let result: FlutterResult
  init(result: @escaping FlutterResult) {
    self.result = result
  }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else {
      result(nil)
      return
    }
    do {
      let data = try Data(contentsOf: url)
      result(data.base64EncodedString())
    } catch {
      result(FlutterError(code: "READ_CERT_FAILED", message: error.localizedDescription, details: nil))
    }
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    result(nil)
  }
}
