import Foundation

/// The sign-in screens' words, the same on every client (fixtures/sign_in_text.json, which the
/// web's Wx.SignInText reads). The apps' sign-in is for our server; `otherServer` shows a field for
/// another one's address (SignInServer).
public enum SignInText {
    public static let tagline = String(localized: "To-do lists for you and the people you share them with. Free, and run by volunteers.")
    public static let emailButton = String(localized: "Email Me a Code")
    public static let codeButton = String(localized: "Sign In")
    public static let appleButton = String(localized: "Sign in with Apple")
    public static let newHere = String(localized: "New here? Signing in creates your account.")
    /// Instead of `newHere`, where only whoever runs the server adds people.
    public static let askToBeAdded = String(localized: "No account? Ask whoever runs this server to add you.")
    public static let otherServer = String(localized: "Use another server…")
    /// The way back from the address field.
    public static let useOurs = String(localized: "Use Wxnderlist")
    /// The address field's placeholder.
    public static let serverExample = "wx.example.com"
    public static let serverMissing = String(localized: "Type your server's address first, like wx.example.com.")
    public static let notAServer = String(localized: "That isn't a server's address. Type one like wx.example.com.")
    public static func nothingAnswered(at server: String) -> String { String(localized: "Nothing answered at \(server). Check the address, and that the server is on.") }
    public static let withoutHTTPS = String(localized: "If it has no https, type http:// in front of the address.")
    /// On a server that sends no email: how to get in, and where the code comes from.
    public static let noEmail = String(localized: "This server doesn't send email. The easiest way in is to open a sign-in link here: from whoever runs the server, or from a device you're signed in on (Settings ▸ Devices & Security ▸ Add a Device).")
    public static let orCode = String(localized: "Or type your email and the code from that device.")
    /// Under the ways of signing in, for our own servers only (`SignInServer.asksToAgree`): the
    /// Terms and the Privacy Policy take the places, as links.
    public static let agree = String(localized: "By continuing, you agree to our %@. Our %@ says what we do with your data.")
    public static let terms = String(localized: "Terms of Service")
    public static let termsURL = "https://wxnderlist.app/terms"
    public static let privacy = String(localized: "Privacy Policy")
    public static let privacyURL = "https://wxnderlist.app/privacy"

    /// `agree`, with its two links.
    public static var agreement: AttributedString {
        var text = AttributedString(), rest = agree[...]
        for (title, url) in [(terms, termsURL), (privacy, privacyURL)] {
            guard let place = rest.range(of: "%@") else { break }
            text += AttributedString(rest[..<place.lowerBound])
            var link = AttributedString(title)
            link.link = URL(string: url)
            text += link
            rest = rest[place.upperBound...]
        }
        return text + AttributedString(rest)
    }
}
