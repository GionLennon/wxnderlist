# assert_receive (and assert_reply, assert_push) waits up to five seconds, not ExUnit's 100 ms: a
# reply that comes is seen at once either way, and a busy Mac (a build, a simulator, other
# checkouts' suites) can take longer than a second to answer. refute_receive keeps its own short wait.
ExUnit.start(assert_receive_timeout: 5_000)
Ecto.Adapters.SQL.Sandbox.mode(Wx.Repo, :manual)
