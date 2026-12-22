import SwiftUI
import WxCore

/// This device's app icon. iOS says so in an alert each time it changes, so it changes only when
/// someone here picks a theme or an icon, never when a theme arrives from another device.
@Observable final class AppIcon {
    static let shared = AppIcon()
    private(set) var choice = AppIconChoice(from: .standard)
    /// The theme whose icon is on the Home Screen, or is about to be.
    private(set) var showing = Theme.appIcon(named: UIApplication.shared.alternateIconName)

    func choose(_ choice: AppIconChoice, theme: Theme) {
        self.choice = choice
        choice.save(to: .standard)
        show(choice.icon(theme: theme))
    }

    /// A theme was picked on this device.
    func themePicked(_ theme: Theme) { show(choice.icon(theme: theme)) }

    private func show(_ icon: Theme) {
        guard icon != showing else { return }
        // Ringed at once: iOS answers only when its alert is closed.
        showing = icon
        Task {
            try? await UIApplication.shared.setAlternateIconName(icon.appIconName)
            // What iOS shows now, also when it refused.
            showing = Theme.appIcon(named: UIApplication.shared.alternateIconName)
        }
    }
}

/// Settings ▸ Appearance's app icons: one per theme, the one showing ringed, and Match theme.
struct AppIconSection: View {
    let theme: Theme
    let dark: Bool
    private let icon = AppIcon.shared
    private static let size: CGFloat = 64

    var body: some View {
        Section("App icon") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 16) {
                ForEach(Theme.all) { theme in
                    Button { icon.choose(.picking(theme), theme: self.theme) } label: { picture(theme) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.top, 18)
            .padding(.bottom, 16)
            .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
            Toggle("Match theme", isOn: Binding(get: { icon.choice.matchesTheme },
                                                set: { icon.choose(.matching($0, showing: icon.showing), theme: theme) }))
        }
    }

    private func picture(_ theme: Theme) -> some View {
        let selected = theme == icon.showing
        let ring = CGFloat(AppIconRing.gap + AppIconRing.width / 2)
        return VStack(spacing: 9) {
            Image(theme.appIconPicture).resizable()
                .frame(width: Self.size, height: Self.size)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: AppIconRing.radius(Double(Self.size)))
                            .stroke(Color(css: theme.set(dark: dark).colors.ribbon), lineWidth: AppIconRing.width)
                            .padding(-ring)
                    }
                }
            Text(theme.name).font(.system(size: ThemePreview.nameSize, weight: selected ? .semibold : .regular, design: .default))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("app-icon-\(theme.name)")
    }
}
