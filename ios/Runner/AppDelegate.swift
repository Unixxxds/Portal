import AVFoundation
import CallKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, CXProviderDelegate {
  private var callKitChannel: FlutterMethodChannel?
  private lazy var callKitProvider: CXProvider = {
    let config = CXProviderConfiguration(localizedName: "Portal")
    config.supportsVideo = false
    config.maximumCallsPerCallGroup = 1
    config.supportedHandleTypes = [.generic]
    config.includesCallsInRecents = true
    let provider = CXProvider(configuration: config)
    provider.setDelegate(self, queue: nil)
    return provider
  }()
  private var activeCallUUIDs: [String: UUID] = [:]

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let iconChannel = FlutterMethodChannel(
        name: "portal/app_icon",
        binaryMessenger: controller.binaryMessenger
      )
      iconChannel.setMethodCallHandler { call, result in
        if call.method == "setAppIcon" {
          let args = call.arguments as? [String: Any]
          let key = args?["icon"] as? String ?? "default"
          let iconName: String? = (key == "default") ? nil : key
          guard UIApplication.shared.supportsAlternateIcons else {
            result(FlutterError(code: "UNSUPPORTED", message: "Alternate icons not supported", details: nil))
            return
          }
          UIApplication.shared.setAlternateIconName(iconName) { error in
            if let error = error {
              result(FlutterError(code: "ICON_ERROR", message: error.localizedDescription, details: nil))
            } else {
              result(true)
            }
          }
        } else if call.method == "getAppIcon" {
          result(UIApplication.shared.alternateIconName ?? "default")
        } else {
          result(FlutterMethodNotImplemented)
        }
      }

      let ckChannel = FlutterMethodChannel(
        name: "portal/callkit",
        binaryMessenger: controller.binaryMessenger
      )
      self.callKitChannel = ckChannel
      ckChannel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        let args = call.arguments as? [String: Any]
        let callId = args?["callId"] as? String ?? ""

        switch call.method {
        case "reportIncomingCall":
          let callerName = args?["callerName"] as? String ?? "Portal"
          guard !callId.isEmpty else {
            result(false)
            return
          }
          let uuid = self.activeCallUUIDs[callId] ?? UUID()
          self.activeCallUUIDs[callId] = uuid

          let update = CXCallUpdate()
          update.remoteHandle = CXHandle(type: .generic, value: callerName)
          update.localizedCallerName = callerName
          update.hasVideo = false
          update.supportsHolding = false
          update.supportsGrouping = false
          update.supportsUngrouping = false
          update.supportsDTMF = false

          self.callKitProvider.reportNewIncomingCall(with: uuid, update: update) { error in
            if let error = error {
              self.activeCallUUIDs.removeValue(forKey: callId)
              result(FlutterError(code: "CALLKIT_ERROR", message: error.localizedDescription, details: nil))
            } else {
              result(true)
            }
          }

        case "endCall":
          if let uuid = self.activeCallUUIDs.removeValue(forKey: callId) {
            self.callKitProvider.reportCall(with: uuid, endedAt: Date(), reason: .remoteEnded)
          }
          result(true)

        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func callId(for uuid: UUID) -> String? {
    return activeCallUUIDs.first(where: { $0.value == uuid })?.key
  }

  func providerDidReset(_ provider: CXProvider) {
    activeCallUUIDs.removeAll()
  }

  func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
    if let cid = callId(for: action.callUUID) {
      DispatchQueue.main.async {
        self.callKitChannel?.invokeMethod("onAccept", arguments: ["callId": cid])
      }
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    if let cid = callId(for: action.callUUID) {
      activeCallUUIDs.removeValue(forKey: cid)
      DispatchQueue.main.async {
        self.callKitChannel?.invokeMethod("onDeclineOrEnd", arguments: ["callId": cid])
      }
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
    if let cid = callId(for: action.callUUID) {
      DispatchQueue.main.async {
        self.callKitChannel?.invokeMethod("onMuteChanged", arguments: [
          "callId": cid,
          "muted": action.isMuted,
        ])
      }
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
    do {
      try audioSession.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .defaultToSpeaker])
      try audioSession.setActive(true)
    } catch {}
  }
}
