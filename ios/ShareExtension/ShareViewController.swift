import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WxCore

/// "Add to Wxnderlist" in the share sheet: a link, a page or some text
/// becomes a to-do in your Inbox. It only drops a small file in the app
/// group (`SharedInbox`); the app adds it the next time it's open, so this
/// works offline and never touches the database.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let model = ShareModel()
        let host = UIHostingController(rootView: ShareView(model: model, done: { [weak self] added in
            if added { self?.extensionContext?.completeRequest(returningItems: nil) }
            else { self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) }
        }))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { await model.load(extensionContext?.inputItems as? [NSExtensionItem] ?? []) }
    }
}

@Observable
final class ShareModel {
    var title = ""
    var url: String?
    var text: String?
    var pageTitle: String?
    /// What Safari's preprocessing found on the page (Preprocess.js).
    var page: [String: Any]?
    var error: String?
    /// The lists the app last published, and the one picked (remembered).
    let lists = SharedInbox.lists()
    var listID: String = UserDefaults(suiteName: SharedInbox.appGroup)?.string(forKey: "share.lastList") ?? ""
    /// The link's page, read on the phone (its picture, title, site), once it's loaded.
    var preview: LinkPreview?
    var image: UIImage?
    var loadingPreview = false

    func load(_ items: [NSExtensionItem]) async {
        for item in items {
            if pageTitle == nil, let t = item.attributedContentText?.string, !t.isEmpty { pageTitle = t }
            for provider in item.attachments ?? [] {
                if page == nil, provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier),
                   let results = try? await provider.loadItem(forTypeIdentifier: UTType.propertyList.identifier) as? NSDictionary,
                   let found = results[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any] {
                    page = found
                }
                if url == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let u = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                    url = u.absoluteString
                } else if text == nil, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let s = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                    text = s
                }
            }
        }
        if url == nil, let found = page?["url"] as? String { url = found }
        title = captured?.title ?? ""
        if !lists.contains(where: { $0.id == listID }) { listID = lists.first?.id ?? "" }
        await loadPreview()
    }

    /// The card: the page's picture and title (the title field takes it unless one was typed).
    func loadPreview() async {
        guard let url, url.lowercased().hasPrefix("http") else { return }
        loadingPreview = true
        let found = await LinkPreviews.shared.preview(url)
        loadingPreview = false
        preview = found.preview
        image = found.image.flatMap { UIImage(contentsOfFile: $0.path) }
        title = SharedInbox.titleAfterPreview(title, captured: captured?.title ?? "", previewTitle: found.preview.title)
    }

    /// The site, as people say it: "instagram.com".
    var site: String? {
        guard let url, let host = URL(string: url)?.host() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// What was shared: the page with its details when Safari ran the script, else the link and text.
    var captured: SharedInbox.Item? {
        page.flatMap(SharedInbox.Item.from(page:)) ?? SharedInbox.Item.from(text: text, url: url, pageTitle: pageTitle)
    }

    func add() -> Bool {
        guard var item = captured ?? SharedInbox.Item.from(text: title, url: nil) else { return false }
        let typed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { item.title = typed }
        if lists.contains(where: { $0.id == listID }) {
            item.listID = listID
            UserDefaults(suiteName: SharedInbox.appGroup)?.set(listID, forKey: "share.lastList")
        }
        do {
            try SharedInbox.add(item)
            return true
        } catch {
            self.error = String(localized: "Couldn't save it. Open Wxnderlist once, then try again.")
            return false
        }
    }
}

struct ShareView: View {
    @Bindable var model: ShareModel
    let done: (Bool) -> Void

    var canAdd: Bool { !model.title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if model.url != nil { card }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Title").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        TextField("To-do", text: $model.title, axis: .vertical)
                            .font(.body)
                            .lineLimit(1...4)
                            .padding(12)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    if !model.lists.isEmpty {
                        HStack {
                            Text("List").font(.body)
                            Spacer()
                            Menu {
                                Picker("List", selection: $model.listID) {
                                    ForEach(model.lists) { Text($0.title).tag($0.id) }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(model.lists.first { $0.id == model.listID }?.title ?? String(localized: "Inbox"))
                                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                                }
                            }
                            .accessibilityLabel("List")
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    if let error = model.error { Text(error).foregroundStyle(.red) }
                    Text(model.lists.isEmpty ? "Goes to your Inbox." : "Added when Wxnderlist next opens.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) {
                Button { if model.add() { done(true) } } label: {
                    Text("Add").font(.headline).frame(maxWidth: .infinity).frame(height: 34)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(!canAdd)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .navigationTitle("Add to Wxnderlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(false) } }
            }
        }
    }

    /// The link as a card: its picture (when the page has one), its title, its site.
    var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let image = model.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .clipped()
            } else if model.loadingPreview {
                Rectangle().fill(Color(.tertiarySystemFill)).frame(height: 180)
                    .overlay { ProgressView() }
            }
            VStack(alignment: .leading, spacing: 4) {
                if let title = model.preview?.title, !title.isEmpty {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(2)
                }
                if let site = model.site {
                    Label(site, systemImage: "link").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
