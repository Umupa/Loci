import AVFoundation
import LociMobileUI
import SwiftUI
import UIKit
import VisionKit

extension Camera where Viewfinder == QRViewfinder {
  /// This phone's camera: VisionKit's scanner when the device has one and the person allows it.
  @MainActor static var onThisPhone: Self {
    Camera(
      access: currentAccess, request: requestAccess,
      openSettings: {
        if let settings = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(settings) }
      },
      viewfinder: { found in QRViewfinder(found: found) })
  }

  @MainActor private static var currentAccess: CameraAccess {
    guard DataScannerViewController.isSupported else { return .unavailable }
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: return DataScannerViewController.isAvailable ? .ready : .unavailable
    case .notDetermined: return .notAsked
    case .denied: return .denied
    default: return .unavailable
    }
  }

  @MainActor private static func requestAccess() async -> CameraAccess {
    _ = await AVCaptureDevice.requestAccess(for: .video)
    return currentAccess
  }
}
