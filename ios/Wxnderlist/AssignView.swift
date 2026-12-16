import SwiftUI
import WxCore

/// Who a to-do can be assigned to, as a native menu's items (as Reminders does it): None, then
/// the list's people (accepted) and your own agents even where they aren't members yet
/// (assigning adds them; not in a shared folder: Store.assignChoices), each with their picture,
/// a ✓ on who it's for. A tap assigns (one write). The detail's Who pill and a row's
/// long-press Assign To both show these.
struct AssignMenuItems: View {
    @Environment(Session.self) var session
    let task: TaskRecord

    var body: some View {
        let _ = session.version
        let agents = session.ownAgents
        // A list in a shared folder: the folder's people (the server's rule).
        let choices = (try? session.store.assignChoices(inList: task.listID, ownAgents: agents.map(\.id))) ?? []
        Toggle("None", isOn: choice(nil))
        Divider()
        ForEach(choices, id: \.self) { id in
            Toggle(isOn: choice(id)) {
                // Name and picture only, as Reminders shows them (a toggle's menu item drops a subtitle,
                // and a menu draws its text in one colour): an agent's says whose on the line, "Claude (Ann)".
                Label {
                    Text(member(id, agents: agents).plain)
                } icon: {
                    Image(uiImage: AssignAvatar.image(id, session: session))
                }
            }
            .accessibilityIdentifier("assign:\(name(id, agents: agents))")
            .accessibilityLabel(member(id, agents: agents).spoken)
        }
        if choices.filter({ $0 != session.me }).isEmpty {
            // Nobody else here yet (the design's popover says so too).
            Button("Share the list to assign others") {}.disabled(true)
        }
    }

    /// On while it's this one's (nil: nobody's); turned on, it's theirs.
    func choice(_ id: String?) -> Binding<Bool> {
        let taskID = task.id, current = task.assigneeID
        return Binding(get: { current == id }, set: { on in
            guard on, current != id else { return }
            session.perform { try await $0.updateTask(taskID) { $0.assigneeID = id } }
        })
    }

    /// "Me" for you (as the pill says it); an agent's own name before it's in the store.
    func name(_ id: String, agents: [Agent]) -> String {
        if id == session.me { return String(localized: "Me") }
        return agents.first(where: { $0.id == id })?.name ?? session.userName(id)
    }

    /// As drawn (MemberName): an agent's with whose it is; one of mine before it's in the store is mine.
    func member(_ id: String, agents: [Agent]) -> MemberName {
        if id == session.me { return MemberName(name: String(localized: "Me"), isAgent: false, ownerName: nil) }
        if let m = session.store.memberName(id) { return m }
        if let mine = agents.first(where: { $0.id == id }) {
            return MemberName(name: mine.name, isAgent: true, ownerName: session.store.memberName(session.me)?.name)
        }
        return session.member(id)
    }
}

/// Someone's picture for a menu item (menus take an image, not a view), as AvatarView draws
/// them (AvatarKind): an agent its hexagon in its colour with still eyes, in the shade for the
/// app's appearance (as AvatarView: a menu shows only an image asset's light one); a person their photo if it's already
/// downloaded (AvatarView downloads it wherever they're shown), else their initials on their colour.
enum AssignAvatar {
    static let size: CGFloat = 24

    @MainActor static func image(_ id: String, session: Session) -> UIImage {
        let user = session.store.avatarUser(id, ownAgents: session.ownAgents.map(\.user))
        switch AvatarKind.of(user) {
        case .agent(let color):
            return agentImage(color, scale: UIScreen.main.scale, dark: session.swatch.dark)
        case .person(let name):
            let face: AnyView
            if let user, let url = FileCache.shared.cachedAvatar(user), let picture = Thumbnail.image(at: url, maxPixelSize: 96) {
                face = AnyView(Image(uiImage: UIImage(cgImage: picture)).resizable().scaledToFill())
            } else {
                face = AnyView(ZStack {
                    Circle().fill(Color(hue: StableHash.hue(name), saturation: 0.45, brightness: 0.75))
                    Text(Initials.of(name)).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
                })
            }
            let renderer = ImageRenderer(content: face.frame(width: size, height: size).clipShape(Circle()))
            renderer.scale = UIScreen.main.scale
            // Drawn as it is: not tinted like a symbol.
            return (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
        }
    }

    /// An agent's face (WxCore's AgentFaceImage), drawn as it is (not tinted like a symbol).
    static func agentImage(_ color: AgentColor, scale: CGFloat, dark: Bool) -> UIImage {
        guard let cg = AgentFaceImage.cgImage(color, side: size, scale: scale, dark: dark) else { return UIImage() }
        return UIImage(cgImage: cg, scale: scale, orientation: .up).withRenderingMode(.alwaysOriginal)
    }
}
