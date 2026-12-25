import AVFoundation
import Flutter
import Photos
import PhotosUI
import UIKit
import WidgetKit

@main
@objc
class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, PHPickerViewControllerDelegate
{
  private var pending: FlutterResult?
  private let group = "group.com.example.kidPhotoPlayer"

  func didInitializeImplicitFlutterEngine(_ bridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: bridge.pluginRegistry)
    guard let registrar = bridge.pluginRegistry.registrar(forPlugin: "JournalPlatform") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "buding/native", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else { return }
      switch call.method {
      case "poster":
        guard let args = call.arguments as? [String: String], let path = args["path"],
          let out = args["out"]
        else {
          reply(nil)
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
          generator.appliesPreferredTrackTransform = true
          generator.maximumSize = CGSize(width: 720, height: 720)
          do {
            let image = try generator.copyCGImage(at: .zero, actualTime: nil)
            try UIImage(cgImage: image).jpegData(compressionQuality: 0.86)?.write(
              to: URL(fileURLWithPath: out))
            DispatchQueue.main.async { reply(nil) }
          } catch {
            DispatchQueue.main.async {
              reply(FlutterError(code: "poster", message: "视频封面不可用", details: nil))
            }
          }
        }
      case "widget":
        guard let rows = call.arguments as? [[String: Any]],
          let directory = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: group),
          let suite = UserDefaults(suiteName: group)
        else {
          reply(FlutterError(code: "group", message: "请配置 App Group", details: nil))
          return
        }
        for key in suite.stringArray(forKey: "days") ?? [] {
          suite.removeObject(forKey: key)
          try? FileManager.default.removeItem(at: directory.appendingPathComponent(key))
        }
        var keys = [String]()
        for row in rows {
          guard let key = row["day"] as? String else { continue }
          if let photo = row["bytes"] as? FlutterStandardTypedData {
            try? photo.data.write(to: directory.appendingPathComponent(key), options: .atomic)
          }
          suite.set(row["label"], forKey: key)
          keys.append(key)
        }
        suite.set(keys, forKey: "days")
        WidgetCenter.shared.reloadTimelines(ofKind: "BudingJournal")
        reply(nil)
      case "live":
        guard pending == nil,
          let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController
        else {
          reply(nil)
          return
        }
        var config = PHPickerConfiguration()
        config.filter = .livePhotos
        config.selectionLimit = 1
        pending = reply
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        root.present(picker, animated: true)
      default: reply(FlutterMethodNotImplemented)
      }
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let reply = pending else { return }
    pending = nil
    guard let item = results.first else {
      reply(nil)
      return
    }
    item.itemProvider.loadObject(ofClass: PHLivePhoto.self) { object, _ in
      let failure = {
        DispatchQueue.main.async {
          reply(FlutterError(code: "live", message: "无法提取实况照片", details: nil))
        }
      }
      guard let live = object as? PHLivePhoto else {
        failure()
        return
      }
      let assets = PHAssetResource.assetResources(for: live)
      guard let still = assets.first(where: { $0.type == .photo || $0.type == .fullSizePhoto }),
        let video = assets.first(where: {
          $0.type == .pairedVideo || $0.type == .fullSizePairedVideo
        })
      else {
        failure()
        return
      }
      let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let image = base.appendingPathExtension((still.originalFilename as NSString).pathExtension)
      let mov = base.appendingPathExtension("mov")
      let manager = PHAssetResourceManager.default()
      manager.writeData(for: still, toFile: image, options: nil) { err in
        if err != nil {
          failure()
          return
        }
        manager.writeData(for: video, toFile: mov, options: nil) { err in
          if err != nil {
            failure()
            return
          }
          DispatchQueue.main.async { reply([image.path, mov.path]) }
        }
      }
    }
  }
}
