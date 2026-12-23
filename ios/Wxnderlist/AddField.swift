import AVFoundation
import Speech
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit
import WxCore

// The add field's helpers: the mic (speech to text, on the phone only), the
// document scanner, and adding a photo or scan to a list as a file item.

/// Speech to text for the add field. Runs on the phone only (never Apple's
/// servers), so it's offered only where the phone can do that.
@MainActor @Observable final class Dictation {
    private(set) var listening = false
    /// Why it couldn't start (permission refused), shown once.
    var problem: String?

    private var engine: AVAudioEngine?
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?

    static var available: Bool { SFSpeechRecognizer()?.supportsOnDeviceRecognition == true }

    /// What's been said, kept across pauses (the recognizer starts over after one).
    private var transcript = DictationTranscript()

    /// Starts listening. `heard` gets the whole text so far each time it changes.
    func start(heard: @escaping @MainActor (String) -> Void) async {
        guard !listening else { return }
        guard await Self.allowed() else {
            problem = String(localized: "To type by voice, allow the microphone and speech recognition for Wxnderlist in Settings.")
            return
        }
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        let engine = AVAudioEngine()
        do {
            try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
            try AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)
            Self.feed(engine, into: request)
            engine.prepare()
            try engine.start()
        } catch {
            return
        }
        self.engine = engine
        self.request = request
        listening = true
        transcript = DictationTranscript()
        task = Self.recognize(recognizer, request) { [weak self] text, finished in
            if let text, let self, let shown = self.transcript.heard(text) { heard(shown) }
            if finished { self?.stop() }
        }
    }

    /// Stops for good: what was said has been added, so its last words (they come after
    /// the stop) aren't put back in the field. The mic's own stop keeps them.
    func cancel() {
        transcript.close()
        stop()
    }

    func stop() {
        guard listening else { return }
        listening = false
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        engine = nil; request = nil; task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // Not on the main actor either: the permission answer comes on a background queue,
    // and a main-actor closure called there traps (Swift checks isolation at run time).
    private nonisolated static func allowed() async -> Bool {
        let speech = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    // Not on the main actor: the audio and the recognizer call these on their own threads.
    private nonisolated static func feed(_ engine: AVAudioEngine, into request: SFSpeechAudioBufferRecognitionRequest) {
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                              update: @escaping @MainActor (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let finished = error != nil || result?.isFinal == true
            Task { @MainActor in update(text, finished) }
        }
    }
}

/// Apple's document scanner; the pages come back as one PDF.
struct DocumentScanner: UIViewControllerRepresentable {
    let onPDF: (Data) -> Void
    @Environment(\.dismiss) var dismiss

    static var available: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScanner
        init(_ parent: DocumentScanner) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let pages = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            parent.onPDF(Self.pdf(pages))
            parent.dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.dismiss() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.dismiss() }

        /// Each page at its own size.
        static func pdf(_ pages: [UIImage]) -> Data {
            let first = pages.first?.size ?? CGSize(width: 612, height: 792)
            return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: first)).pdfData { context in
                for page in pages {
                    context.beginPage(withBounds: CGRect(origin: .zero, size: page.size), pageInfo: [:])
                    page.draw(at: .zero)
                }
            }
        }
    }
}

enum AddedFile {
    /// Adds bytes to a list as a file item. The file keeps its name (it's the
    /// item's title) in a folder of its own, where the upload reads it at sync time.
    static func add(_ session: Session, data: Data, name: String, type: String, to listID: String) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Uploads").appendingPathComponent(UUIDv7.generate())
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        guard (try? data.write(to: url)) != nil else { return }
        let path = url.path
        session.perform { _ = try await $0.addFileItem(toList: listID, path: path, contentType: type) }
    }

    /// "Photo Dec 4 at 5.30 PM.jpg": a name that says what and when.
    nonisolated static func name(_ what: String, ext: String, now: Date = .now) -> String {
        let when = now.formatted(.dateTime.month(.abbreviated).day().hour().minute()).replacingOccurrences(of: ":", with: ".")
        return "\(what) \(when).\(ext)"
    }
}


/// The add field: a text view that grows to four lines (Return in it adds; pasted lines
/// stay) and takes pasted images too (the keyboard's "Paste from Screenshots", the edit
/// menu's Paste), each added as a photo item. SwiftUI's TextField takes only text, so a
/// pasted screenshot did nothing.
struct AddTextField: UIViewRepresentable {
    @Binding var text: String
    /// Typing in it (the keyboard is up): set from here and followed.
    @Binding var focused: Bool
    let placeholder: String
    let swatch: Swatch
    /// Pasted images (JPEG); nil: it takes only text.
    var pasteImages: (([Data]) -> Void)?
    /// Return typed (the keyboard's blue key, or a hardware keyboard's), wherever the cursor is:
    /// it adds what's there and types no line break. Pasted lines still stay.
    var onReturn: (() -> Void)?

    static let maxLines: CGFloat = 4

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> AddTextView {
        let view = AddTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        // It always scrolls: as tall as its words up to four lines, it has nothing to scroll.
        // (Turning scrolling on and off as it grows moved the words back to the top on every key.)
        view.isScrollEnabled = true
        view.showsVerticalScrollIndicator = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        view.returnKeyType = .done
        view.accessibilityIdentifier = "addField"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.addSubview(view.placeholderLabel)
        return view
    }

    func updateUIView(_ view: AddTextView, context: Context) {
        context.coordinator.parent = self
        let font = Self.font(swatch.appearance.font.design)
        if view.font != font { view.font = font; view.placeholderLabel.font = font }
        view.textColor = UIColor(swatch.fgPrimary)
        view.tintColor = UIColor(swatch.link)
        view.placeholderLabel.text = placeholder
        // As bright as the home screen's search field's prompt: the primary text colour at 55%.
        view.placeholderLabel.textColor = UIColor(swatch.fgPrimary).withAlphaComponent(0.55)
        if view.text != text { view.text = text }
        view.placeholderLabel.isHidden = !text.isEmpty
        view.accessibilityLabel = text.isEmpty ? placeholder : nil
        view.pasteImages = pasteImages
        // Focus follows the binding (after this update: a responder change inside one warns).
        if focused != view.isFirstResponder {
            let focus = focused
            DispatchQueue.main.async { _ = focus ? view.becomeFirstResponder() : view.resignFirstResponder() }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: AddTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 240
        let font = view.font ?? Self.font(.default)
        let most = ceil(font.lineHeight * Self.maxLines)
        // Past four lines it scrolls. The words are measured on their own: asking the text view
        // to measure itself lays it out again and moves it while it's being typed in.
        return CGSize(width: width, height: max(ceil(font.lineHeight), min(Self.height(of: view.text ?? "", font: font, width: width), most)))
    }

    /// How tall the words are at this width (a line break at the end starts another line).
    static func height(of text: String, font: UIFont, width: CGFloat) -> CGFloat {
        let measured = text.hasSuffix("\n") || text.isEmpty ? text + " " : text
        let rect = (measured as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                       options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                       attributes: [.font: font], context: nil)
        return ceil(rect.height)
    }

    /// The body font in the theme's design.
    static func font(_ design: Font.Design) -> UIFont {
        let body = UIFont.preferredFont(forTextStyle: .body)
        let system: UIFontDescriptor.SystemDesign = switch design {
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        default: .default
        }
        guard let descriptor = body.fontDescriptor.withDesign(system) else { return body }
        return UIFont(descriptor: descriptor, size: body.pointSize)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AddTextField
        init(_ parent: AddTextField) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
            (view as? AddTextView)?.placeholderLabel.isHidden = !view.text.isEmpty
            view.invalidateIntrinsicContentSize()
        }
        /// A Return typed in the middle of the text adds, as one at the end does.
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText typed: String) -> Bool {
            guard typed == "\n", let onReturn = parent.onReturn else { return true }
            onReturn()
            return false
        }
        func textViewDidBeginEditing(_ view: UITextView) { if !parent.focused { parent.focused = true } }
        func textViewDidEndEditing(_ view: UITextView) { if parent.focused { parent.focused = false } }
    }
}

#if DEBUG
/// How often the add field scrolled back up while typing at its end (automation reads it: "add-jumps").
@Observable final class AddFieldJumps {
    static let shared = AddFieldJumps()
    var count = 0
}
#endif

final class AddTextView: UITextView {
    #if DEBUG
    override var contentOffset: CGPoint {
        didSet {
            guard contentOffset.y < oldValue.y - 0.5, isFirstResponder, selectedRange.length == 0,
                  selectedRange.location == (text as NSString).length else { return }
            DispatchQueue.main.async { AddFieldJumps.shared.count += 1 }
        }
    }
    #endif

    let placeholderLabel: UILabel = {
        let label = UILabel()
        label.isAccessibilityElement = false
        label.numberOfLines = 1
        return label
    }()

    var pasteImages: (([Data]) -> Void)? {
        didSet {
            let configuration = UIPasteConfiguration(forAccepting: NSString.self)
            if pasteImages != nil { configuration.addTypeIdentifiers(forAccepting: UIImage.self) }
            pasteConfiguration = configuration
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeholderLabel.frame = CGRect(x: 0, y: 0, width: bounds.width, height: font?.lineHeight ?? bounds.height)
    }

    /// Images and no text on the pasteboard: they're what a paste adds.
    private var imagesToPaste: Bool {
        pasteImages != nil && UIPasteboard.general.hasImages && !UIPasteboard.general.hasStrings
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), imagesToPaste { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        guard imagesToPaste, let pasteImages else { return super.paste(sender) }
        pasteImages((UIPasteboard.general.images ?? []).compactMap { $0.jpegData(compressionQuality: 0.85) })
    }

    /// The keyboard's paste suggestions come this way.
    override func paste(itemProviders: [NSItemProvider]) {
        let images = itemProviders.filter { $0.canLoadObject(ofClass: UIImage.self) }
        guard let pasteImages, !images.isEmpty, !itemProviders.contains(where: { $0.canLoadObject(ofClass: NSString.self) }) else {
            return super.paste(itemProviders: itemProviders)
        }
        Task { @MainActor in
            var all: [Data] = []
            for provider in images {
                let image: UIImage? = await withCheckedContinuation { done in
                    _ = provider.loadObject(ofClass: UIImage.self) { object, _ in done.resume(returning: object as? UIImage) }
                }
                if let data = image?.jpegData(compressionQuality: 0.85) { all.append(data) }
            }
            pasteImages(all)
        }
    }
}
