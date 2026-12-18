# Trying it without an account

**Try It Without an Account** on the sign-in screen makes an account with no email. Everything that needs nobody else works, and it's all saved on the server as usual.

- **The device's token is the only way in.** Delete the app or sign out before adding an email, and what's in it is gone. The apps say so, and ask before signing out.
- **Adding an email or Apple ID** (Settings) keeps the same account and everything in it. After that it's an ordinary account.
- **Sharing needs an email**: inviting, joining and invite links. So do agents: a guest can't make one.
- **An email that already has an account** can't be added. Only someone who reads that address's mail is told.
- **Limits**: 5 new ones a day from one network, 2,000 a day in all (`guest` in `fixtures/rates.json`). They're counted like the other [rate limits](limits.md): in memory, hashed. No address is stored.
- **Deleting it** asks once. There's no email to send a code to, as other accounts get.
- **Abandoned ones** (no device for 90 days) are deleted.

On with `TRY_WITHOUT_ACCOUNT=on`; otherwise off, and always off on a [self-hosted server](self-hosting.md#people). Behind a proxy, set `CLIENT_IP_HEADER` to the header it puts the visitor's address in, and only if the proxy replaces one a visitor sends (Fly does with `fly-client-ip`). Without it, everyone behind the proxy counts as one network.

The code is `Wx.Guests`, its tests `server/test/wx/guests_test.exs`.
