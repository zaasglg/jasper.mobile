import AVFoundation
import Flutter
import home_widget
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var pushNotifications: IOSPushNotifications?
  private var systemIncomingCall: SystemIncomingCall?
  private var assistantChannel: FlutterMethodChannel?
  private var shareChannel: FlutterMethodChannel?
  private var videoNoteChannel: FlutterMethodChannel?
  private var assistantObserver: NSObjectProtocol?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "JosparVideoNotePreview") {
      let videoNotes = FlutterMethodChannel(name: "jospar/video_note_preview", binaryMessenger: registrar.messenger())
      videoNoteChannel = videoNotes
      videoNotes.setMethodCallHandler(Self.handleVideoNotePreview)
    }
    if #available(iOS 17, *) {
      HomeWidgetBackgroundWorker.setPluginRegistrantCallback { registry in
        GeneratedPluginRegistrant.register(with: registry)
      }
    }
    if let controller = window?.rootViewController as? FlutterViewController {
      let imports = FlutterMethodChannel(name: "jospar/shared_imports", binaryMessenger: controller.binaryMessenger)
      shareChannel = imports
      imports.setMethodCallHandler(Self.handleSharedImport)
      pushNotifications = IOSPushNotifications(messenger: controller.binaryMessenger)
      UNUserNotificationCenter.current().delegate = self
      systemIncomingCall = SystemIncomingCall(messenger: controller.binaryMessenger)
      let channel = FlutterMethodChannel(name: "jospar/assistant_launch", binaryMessenger: controller.binaryMessenger)
      assistantChannel = channel
      channel.setMethodCallHandler { call, result in
        if call.method == "consumePendingLaunch" {
          let pending = UserDefaults.standard.bool(forKey: AssistantLaunchBridge.pendingKey)
          UserDefaults.standard.removeObject(forKey: AssistantLaunchBridge.pendingKey)
          result(pending)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
      assistantObserver = NotificationCenter.default.addObserver(
        forName: AssistantLaunchBridge.notification, object: nil, queue: .main
      ) { [weak self] _ in
        self?.assistantChannel?.invokeMethod("openAssistant", arguments: nil)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private static func handleVideoNotePreview(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "thumbnail", let path = call.arguments as? String else {
      result(FlutterMethodNotImplemented)
      return
    }
    DispatchQueue.global(qos: .utility).async {
      let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(width: 320, height: 320)
      let previewTime = CMTime(value: 120, timescale: 1000)
      let frame = (try? generator.copyCGImage(at: previewTime, actualTime: nil))
        ?? (try? generator.copyCGImage(at: .zero, actualTime: nil))
      let data = frame.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.78) }
      DispatchQueue.main.async { result(data.map { FlutterStandardTypedData(bytes: $0) }) }
    }
  }

  private static func handleSharedImport(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let manager = FileManager.default
    guard let container = manager.containerURL(forSecurityApplicationGroupIdentifier: "group.com.josparbee.app") else {
      result(FlutterError(code: "container_unavailable", message: nil, details: nil))
      return
    }
    let queue = container.appendingPathComponent("SharedImports", isDirectory: true)
    do {
      switch call.method {
      case "next":
        guard manager.fileExists(atPath: queue.path) else { result(nil); return }
        let entries = try manager.contentsOfDirectory(at: queue, includingPropertiesForKeys: [.creationDateKey])
        let directory = entries.filter { UUID(uuidString: $0.lastPathComponent) != nil }.min {
          let first = (try? $0.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
          let second = (try? $1.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
          return first < second
        }
        guard let directory else { result(nil); return }
        let data = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
        guard var manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = manifest["files"] as? [[String: String]]
        else { throw CocoaError(.fileReadCorruptFile) }
        manifest["id"] = directory.lastPathComponent
        manifest["files"] = try files.map { file -> [String: String] in
          guard let id = file["file"], UUID(uuidString: id) != nil, let name = file["name"]
          else { throw CocoaError(.fileReadCorruptFile) }
          return ["id": id, "name": name, "path": directory.appendingPathComponent(id).path]
        }
        result(manifest)
      case "remove":
        guard let id = call.arguments as? String, UUID(uuidString: id) != nil
        else { throw CocoaError(.fileWriteInvalidFileName) }
        let directory = queue.appendingPathComponent(id)
        if manager.fileExists(atPath: directory.path) { try manager.removeItem(at: directory) }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "shared_import_failed", message: nil, details: nil))
    }
  }
  override func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    pushNotifications?.registered(deviceToken)
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    let info = notification.request.content.userInfo
    guard let push = pushNotifications, push.isFirebase(info) else {
      super.userNotificationCenter(center, willPresent: notification, withCompletionHandler: completionHandler)
      return
    }
    completionHandler(push.receive(info, opened: false) ? [.banner, .sound] : [])
  }

  override func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
    let info = response.notification.request.content.userInfo
    guard let push = pushNotifications, push.isFirebase(info) else {
      super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
      return
    }
    _ = push.receive(info, opened: true)
    completionHandler()
  }

}
