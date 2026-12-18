import SwiftUI
import WxCore

/// Someone else has the to-do open: the row's presence capsule (WxCore's PresenceCapsule),
/// drawn from the session's PresenceTimeline and the time. It redraws every frame only until
/// it settles (PresenceCapsule.settlesAt), then once more, and stays still.
struct PresenceCapsuleView: View {
    @Environment(Session.self) var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let capsule: PresenceTimeline.Capsule
    /// How many avatars there's room for (PresenceCapsule.steps).
    var maxAvatars = Int.max

    static var now: Double { Date().timeIntervalSince1970 }

    var body: some View {
        // Still for the checks (WX_NO_ANIMATIONS: they wait for the screen to stop changing).
        let reduced = reduceMotion || Automation.noAnimations
        let settles = PresenceCapsule.settlesAt(capsule, reducedMotion: reduced)
        let swatch = session.swatch
        let colors = PresenceCapsule.colors(swatch.colors)
        // Drawn again when it settles, when the frames stop.
        TimelineView(.explicit([Date(timeIntervalSince1970: settles)])) { _ in
            TimelineView(.animation(paused: Self.now >= settles)) { context in
                let f = PresenceCapsule.frame(capsule, at: max(context.date.timeIntervalSince1970, Self.now), reducedMotion: reduced, maxAvatars: maxAvatars)
                ZStack(alignment: .topLeading) {
                    Canvas { gc, _ in Self.draw(in: &gc, frame: f, colors: colors) }
                        .frame(width: f.width, height: PresenceCapsule.height)
                    ForEach(Array(f.avatars.enumerated()), id: \.element.user) { i, a in
                        AvatarView(userID: a.user, size: PresenceCapsule.avatarSide)
                            .padding(PresenceCapsule.separator)
                            // The ring that parts it from the one before, in the capsule's colour.
                            .background(Circle().fill(i == 0 ? .clear : Color(css: colors.capsule)))
                            .scaleEffect(a.scale)
                            .opacity(a.opacity)
                            .offset(x: a.x - PresenceCapsule.separator, y: (PresenceCapsule.height - PresenceCapsule.avatarSide) / 2 - PresenceCapsule.separator)
                    }
                }
                .frame(width: f.width, height: PresenceCapsule.height, alignment: .topLeading)
                .scaleEffect(f.scale)
                .opacity(f.opacity)
            }
        }
    }

    static func draw(in gc: inout GraphicsContext, frame f: PresenceCapsule.Frame, colors: PresenceCapsule.Colors) {
        let h = PresenceCapsule.height
        gc.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: f.width, height: h), cornerRadius: h / 2), with: .color(Color(css: colors.capsule)))
        for eye in f.eyes {
            if eye.whiteOpacity > 0 {
                gc.fill(Path(ellipseIn: CGRect(x: eye.cx - eye.whiteWidth / 2, y: eye.cy - eye.whiteHeight / 2, width: eye.whiteWidth, height: eye.whiteHeight)),
                        with: .color(Color(css: colors.white).opacity(eye.whiteOpacity)))
            }
            gc.fill(Path(ellipseIn: CGRect(x: eye.pupilX - eye.pupilWidth / 2, y: eye.cy - eye.pupilHeight / 2, width: eye.pupilWidth, height: eye.pupilHeight)),
                    with: .color(Color(css: PresenceCapsule.pupil(colors, open: eye.whiteOpacity))))
        }
    }
}
