import AVFoundation
import CoreImage
import Flutter
import ImageIO
import Photos
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private let worker = DispatchQueue(label: "com.stillwork.app.media", qos: .userInitiated)
    private let renderContext = CIContext()
    private var originalBrightness: CGFloat?

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        let channel = FlutterMethodChannel(
            name: "stillwork/media",
            binaryMessenger: engineBridge.applicationRegistrar.messenger()
        )
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else {
                result(FlutterError(code: "media", message: "The app is closing.", details: nil))
                return
            }
            self.handle(call, result)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(restoreScreen),
            name: UIScene.willDeactivateNotification, object: nil
        )
    }

    @objc private func restoreScreen() {
        setDim(false)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "prepareStorage":
            do {
                guard let path = args["path"] as? String else { throw MediaFailure.invalidInput }
                var folder = URL(fileURLWithPath: path, isDirectory: true)
                var attributes = URLResourceValues()
                attributes.isExcludedFromBackup = true
                try folder.setResourceValues(attributes)
                clearCameraCache()
                result(nil)
            } catch {
                report(error, to: result)
            }
        case "normalize", "export":
            worker.async {
                do {
                    guard let output = args["output"] as? String else { throw MediaFailure.invalidInput }
                    let destination = URL(fileURLWithPath: output)
                    if call.method == "normalize" {
                        guard let input = args["input"] as? String else { throw MediaFailure.invalidInput }
                        try self.normalize(URL(fileURLWithPath: input), destination,
                                           front: args["front"] as? Bool == true)
                    } else {
                        guard let paths = args["frames"] as? [String] else { throw MediaFailure.invalidInput }
                        try self.encode(paths, destination)
                    }
                    DispatchQueue.main.async { result(nil) }
                } catch {
                    DispatchQueue.main.async { self.report(error, to: result) }
                }
            }
        case "save":
            guard let path = args["path"] as? String else {
                report(MediaFailure.invalidInput, to: result)
                return
            }
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                guard status == .authorized || status == .limited else {
                    DispatchQueue.main.async { self.report(MediaFailure.photosDenied, to: result) }
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: URL(fileURLWithPath: path))
                }, completionHandler: { success, error in
                    DispatchQueue.main.async {
                        if success {
                            result(nil)
                        } else {
                            self.report(error ?? MediaFailure.writeFailed, to: result)
                        }
                    }
                })
            }
        case "share":
            guard let path = args["path"] as? String,
                  let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                    .first(where: { $0.activationState == .foregroundActive }),
                  let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
                report(MediaFailure.invalidInput, to: result)
                return
            }
            var presenter = root
            while let next = presenter.presentedViewController { presenter = next }
            let sheet = UIActivityViewController(
                activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil
            )
            sheet.popoverPresentationController?.sourceView = presenter.view
            sheet.popoverPresentationController?.sourceRect = CGRect(
                x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1
            )
            presenter.present(sheet, animated: true)
            result(nil)
        case "awake":
            UIApplication.shared.isIdleTimerDisabled = args["value"] as? Bool == true
            result(nil)
        case "dim":
            setDim(args["value"] as? Bool == true)
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func clearCameraCache() {
        let files = FileManager.default
        let roots = files.urls(for: .documentDirectory, in: .userDomainMask) + [files.temporaryDirectory]
        for root in roots {
            let folder = root.appendingPathComponent("camera/pictures", isDirectory: true)
            let entries = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            for entry in entries ?? [] where entry.lastPathComponent.hasPrefix("CAP_") {
                try? files.removeItem(at: entry)
            }
        }
    }

    private func setDim(_ dim: Bool) {
        guard let screen = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first?.screen else { return }
        if dim {
            if originalBrightness == nil { originalBrightness = screen.brightness }
            screen.brightness = min(screen.brightness, 0.06)
        } else if let originalBrightness {
            screen.brightness = originalBrightness
            self.originalBrightness = nil
        }
    }

    private func report(_ error: Error, to result: FlutterResult) {
        result(FlutterError(code: "media", message: error.localizedDescription, details: nil))
    }

    private let width = 480
    private let height = 640
    private let fps: Int32 = 25
    private var frameBounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private func normalize(_ input: URL, _ output: URL, front: Bool) throws {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
        ]
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw MediaFailure.invalidInput }
        let exif = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[
            kCGImagePropertyOrientation
        ] as? Int ?? 1
        var frame = CIImage(cgImage: image)
        // ImageIO already applies mirrored EXIF orientations.
        if front && ![2, 4, 5, 7].contains(exif) {
            frame = frame.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1,
                                                           tx: frame.extent.width, ty: 0))
        }
        let scale = max(CGFloat(width) / frame.extent.width, CGFloat(height) / frame.extent.height)
        frame = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        frame = frame.transformed(by: CGAffineTransform(
            translationX: (CGFloat(width) - frame.extent.width) / 2,
            y: (CGFloat(height) - frame.extent.height) / 2
        )).cropped(to: frameBounds)
        let qualityKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        try renderContext.writeJPEGRepresentation(
            of: frame, to: output, colorSpace: colorSpace, options: [qualityKey: 0.84]
        )
    }

    private func encode(_ paths: [String], _ output: URL) throws {
        guard !paths.isEmpty else { throw MediaFailure.invalidInput }
        let count = max(paths.count, 2)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 2_000_000,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoAllowFrameReorderingKey: false,
            ],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
        ])
        guard writer.canAdd(input) else { throw MediaFailure.writeFailed }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MediaFailure.writeFailed }
        writer.startSession(atSourceTime: .zero)

        defer {
            if writer.status == .writing { writer.cancelWriting() }
        }

        for index in 0..<count {
            let deadline = ProcessInfo.processInfo.systemUptime + 10
            while !input.isReadyForMoreMediaData && writer.status == .writing {
                guard ProcessInfo.processInfo.systemUptime < deadline else { throw MediaFailure.timeout }
                Thread.sleep(forTimeInterval: 0.005)
            }
            guard writer.status == .writing else { throw writer.error ?? MediaFailure.writeFailed }
            try autoreleasepool {
                let url = URL(fileURLWithPath: paths[min(index, paths.count - 1)])
                guard let frame = CIImage(contentsOf: url), frame.extent == self.frameBounds,
                      let pool = adaptor.pixelBufferPool else { throw MediaFailure.invalidInput }
                var buffer: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
                      let buffer else { throw MediaFailure.writeFailed }
                self.renderContext.render(frame, to: buffer, bounds: self.frameBounds, colorSpace: self.colorSpace)
                let time = CMTime(value: Int64(index), timescale: self.fps)
                guard adaptor.append(buffer, withPresentationTime: time) else {
                    throw writer.error ?? MediaFailure.writeFailed
                }
            }
        }
        writer.endSession(atSourceTime: CMTime(value: Int64(count), timescale: fps))
        input.markAsFinished()
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        guard finished.wait(timeout: .now() + 30) == .success else { throw MediaFailure.timeout }
        guard writer.status == .completed else { throw writer.error ?? MediaFailure.writeFailed }
    }
}

private enum MediaFailure: LocalizedError {
    case invalidInput, writeFailed, timeout, photosDenied

    var errorDescription: String? {
        switch self {
        case .invalidInput: return "A source frame or video could not be opened."
        case .writeFailed: return "The video could not be written."
        case .timeout: return "The video encoder stopped responding."
        case .photosDenied: return "Allow Stillwork to add photos in Settings to save this video."
        }
    }
}
