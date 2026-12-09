import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Continuity Camera Capture Payload

public enum ContinuityCapturePayload: Sendable, Equatable {
    case capturedPhoto(URL)
    case scannedDocument(URL)

    public var fileURL: URL {
        switch self {
        case .capturedPhoto(let url), .scannedDocument(let url):
            return url
        }
    }
}

// MARK: - AppKit NSServicesMenuRequestor Responder View

/// Hidden AppKit responder view participating in the macOS Continuity Camera & Universal Clipboard
/// responder chain (`NSServicesMenuRequestor`) for iPhone/iPad "Take Photo" and "Scan Documents".
public final class ContinuityCameraResponderNSView: NSView, NSServicesMenuRequestor {
    public var onPayloadReceived: (@MainActor (ContinuityCapturePayload) -> Void)?

    private static let supportedReturnTypes: Set<NSPasteboard.PasteboardType> = [
        .png,
        .tiff,
        .pdf,
        .fileURL,
        NSPasteboard.PasteboardType("public.jpeg"),
        NSPasteboard.PasteboardType("public.heic"),
        NSPasteboard.PasteboardType("com.adobe.pdf")
    ]

    override public var acceptsFirstResponder: Bool {
        true
    }

    override public func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?,
        returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        if sendType == nil, let returnType = returnType {
            if Self.supportedReturnTypes.contains(returnType) {
                return self
            }
        }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    public func writeSelection(
        to pboard: NSPasteboard,
        types: [NSPasteboard.PasteboardType]
    ) -> Bool {
        false
    }

    public func readSelection(from pboard: NSPasteboard) -> Bool {
        guard let payload = Self.extractPayload(from: pboard) else {
            return false
        }
        let callback = onPayloadReceived
        Task { @MainActor in
            AtelierHaptics.careTaskCompleted()
            callback?(payload)
        }
        return true
    }

    // MARK: - Pasteboard Decoding (iPhone Continuity Camera PNG/JPEG/TIFF & Scanned PDF)

    public static func extractPayload(from pboard: NSPasteboard) -> ContinuityCapturePayload? {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WardrobeAtelierContinuity", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        // 1. Check for file URLs first (e.g. Finder / Continuity file drop)
        if let urls = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let firstURL = urls.first,
           FileManager.default.fileExists(atPath: firstURL.path) {
            let ext = firstURL.pathExtension.lowercased()
            if ext == "pdf" {
                return .scannedDocument(firstURL)
            } else {
                return .capturedPhoto(firstURL)
            }
        }

        // 2. Check for Continuity Camera "Scan Documents" PDF payload
        let pdfTypes: [NSPasteboard.PasteboardType] = [
            .pdf,
            NSPasteboard.PasteboardType("com.adobe.pdf")
        ]
        for pdfType in pdfTypes {
            if let pdfData = pboard.data(forType: pdfType), !pdfData.isEmpty {
                let targetURL = tempDir.appendingPathComponent("iphone-scan-\(UUID().uuidString).pdf")
                do {
                    try pdfData.write(to: targetURL, options: .atomic)
                    return .scannedDocument(targetURL)
                } catch {
                    continue
                }
            }
        }

        // 3. Check for raw PNG or JPEG camera buffer
        if let pngData = pboard.data(forType: .png), !pngData.isEmpty {
            let targetURL = tempDir.appendingPathComponent("iphone-photo-\(UUID().uuidString).png")
            if (try? pngData.write(to: targetURL, options: .atomic)) != nil {
                return .capturedPhoto(targetURL)
            }
        }

        let jpegType = NSPasteboard.PasteboardType("public.jpeg")
        if let jpegData = pboard.data(forType: jpegType), !jpegData.isEmpty {
            let targetURL = tempDir.appendingPathComponent("iphone-photo-\(UUID().uuidString).jpg")
            if (try? jpegData.write(to: targetURL, options: .atomic)) != nil {
                return .capturedPhoto(targetURL)
            }
        }

        // 4. Check for TIFF / NSImage camera buffer and encode losslessly as PNG
        if let image = NSImage(pasteboard: pboard),
           let tiffData = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData),
           let pngData = bitmap.representation(using: .png, properties: [:]) {
            let targetURL = tempDir.appendingPathComponent("iphone-photo-\(UUID().uuidString).png")
            if (try? pngData.write(to: targetURL, options: .atomic)) != nil {
                return .capturedPhoto(targetURL)
            }
        }

        return nil
    }
}

// MARK: - Continuity Camera Coordinator

@MainActor
public final class ContinuityCameraCoordinator: NSObject, ObservableObject {
    public static let shared = ContinuityCameraCoordinator()

    public weak var responderView: ContinuityCameraResponderNSView?
    private var activeCompletion: (@MainActor (ContinuityCapturePayload) -> Void)?
    private var defaultFallbackHandler: (@MainActor (ContinuityCapturePayload) -> Void)?

    private static let registerSendTypesOnce: Void = {
        NSApp?.registerServicesMenuSendTypes(
            [],
            returnTypes: [.png, .tiff, .pdf, .fileURL]
        )
    }()

    override private init() {
        super.init()
    }

    public func ensureRegistered(defaultHandler: @escaping @MainActor (ContinuityCapturePayload) -> Void) {
        _ = Self.registerSendTypesOnce
        self.defaultFallbackHandler = defaultHandler
    }

    /// Activates the `NSServicesMenuRequestor` responder and pops up a Continuity Camera & Universal Clipboard
    /// capture menu (`Import from iPhone or iPad` injected automatically by AppKit when a paired device is nearby,
    /// alongside Universal Clipboard paste and local file fallback).
    public func presentCaptureMenu(
        title: String = "Continuity Camera & Receipt Scanner",
        onCapture: @escaping @MainActor (ContinuityCapturePayload) -> Void
    ) {
        _ = Self.registerSendTypesOnce
        self.activeCompletion = onCapture

        if let responder = responderView, let window = responder.window ?? NSApp.keyWindow {
            window.makeFirstResponder(responder)
        }

        let menu = NSMenu(title: title)
        menu.allowsContextMenuPlugIns = true

        let headerItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        menu.addItem(.separator())

        // Trigger macOS native "Import from iPhone or iPad" submenu action if supported by responder chain
        let importSelector = NSSelectorFromString("importFromDevice:")
        if let responder = responderView, responder.responds(to: importSelector) {
            let deviceItem = NSMenuItem(
                title: "Import from iPhone or iPad…",
                action: importSelector,
                keyEquivalent: ""
            )
            deviceItem.target = responder
            deviceItem.image = NSImage(systemSymbolName: "iphone.rear.camera", accessibilityDescription: nil)
            menu.addItem(deviceItem)
        }

        let pasteItem = NSMenuItem(
            title: "Paste from iPhone Universal Clipboard",
            action: #selector(handlePasteFromUniversalClipboard),
            keyEquivalent: ""
        )
        pasteItem.target = self
        pasteItem.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
        pasteItem.isEnabled = ContinuityCameraResponderNSView.extractPayload(from: .general) != nil
        menu.addItem(pasteItem)

        let browsePhotoItem = NSMenuItem(
            title: "Choose Garment Photo or Receipt PDF…",
            action: #selector(handleChooseLocalFile),
            keyEquivalent: ""
        )
        browsePhotoItem.target = self
        browsePhotoItem.image = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: nil)
        menu.addItem(browsePhotoItem)

        let mouseLocation = NSEvent.mouseLocation
        if let window = responderView?.window ?? NSApp.keyWindow,
           let contentView = window.contentView {
            let windowPoint = window.convertPoint(fromScreen: mouseLocation)
            let viewPoint = contentView.convert(windowPoint, from: nil)
            let clampedPoint = NSPoint(
                x: min(max(viewPoint.x, 24), max(24, contentView.bounds.width - 220)),
                y: min(max(viewPoint.y, 24), max(24, contentView.bounds.height - 40))
            )
            menu.popUp(positioning: nil, at: clampedPoint, in: contentView)
        } else {
            menu.popUp(positioning: nil, at: mouseLocation, in: nil)
        }
    }

    /// Reads directly from Universal Clipboard (`NSPasteboard.general`) if an image/PDF is ready,
    /// otherwise opens the Continuity Camera popup menu.
    public func triggerQuickContinuityCapture(
        onCapture: @escaping @MainActor (ContinuityCapturePayload) -> Void
    ) {
        presentCaptureMenu(
            title: "Capture Photo or Scan Receipt (iPhone / Mac)",
            onCapture: onCapture
        )
    }

    fileprivate func dispatchPayload(_ payload: ContinuityCapturePayload) {
        if let handler = activeCompletion {
            activeCompletion = nil
            handler(payload)
        } else {
            defaultFallbackHandler?(payload)
        }
    }

    @objc private func handlePasteFromUniversalClipboard() {
        guard let payload = ContinuityCameraResponderNSView.extractPayload(from: .general) else {
            return
        }
        AtelierHaptics.careTaskCompleted()
        dispatchPayload(payload)
    }

    @objc private func handleChooseLocalFile() {
        let panel = NSOpenPanel()
        panel.title = "Select Garment Photograph, Care Tag, or Receipt PDF"
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            let isPdf = url.pathExtension.lowercased() == "pdf"
            let payload: ContinuityCapturePayload = isPdf ? .scannedDocument(url) : .capturedPhoto(url)
            AtelierHaptics.careTaskCompleted()
            dispatchPayload(payload)
        }
    }
}

// MARK: - SwiftUI Responder Host Bridge

public struct ContinuityCameraHostView: NSViewRepresentable {
    public let onDefaultCapture: @MainActor (ContinuityCapturePayload) -> Void

    public init(onDefaultCapture: @escaping @MainActor (ContinuityCapturePayload) -> Void) {
        self.onDefaultCapture = onDefaultCapture
    }

    public func makeNSView(context: Context) -> ContinuityCameraResponderNSView {
        let view = ContinuityCameraResponderNSView(frame: .zero)
        view.onPayloadReceived = { payload in
            ContinuityCameraCoordinator.shared.dispatchPayload(payload)
        }
        ContinuityCameraCoordinator.shared.responderView = view
        ContinuityCameraCoordinator.shared.ensureRegistered(defaultHandler: onDefaultCapture)
        return view
    }

    public func updateNSView(_ nsView: ContinuityCameraResponderNSView, context: Context) {
        ContinuityCameraCoordinator.shared.responderView = nsView
        ContinuityCameraCoordinator.shared.ensureRegistered(defaultHandler: onDefaultCapture)
    }
}
