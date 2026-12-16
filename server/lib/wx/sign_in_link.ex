defmodule Wx.SignInLink do
  @moduledoc """
  The link on a sign-in link's page that opens the app and signs in there:
  `wxnderlist://sign-in?server=<this server's address>&token=<ticket>` (`Wx.SignIn.app_link/1`).
  The apps and `wx` read it with WxCore's `SignInLink` (fixtures/sign_in_links.json).
  """

  def app(server, token), do: "wxnderlist://sign-in?" <> URI.encode_query([{"server", String.trim_trailing(server, "/")}, {"token", token}])

  @doc "Whether the app runs on what sent this User-Agent: iPhone, iPad (which says it's a Mac) or Mac."
  def app_for?(user_agent) when is_binary(user_agent), do: user_agent =~ ~r/iPhone|iPad|iPod|Macintosh/
  def app_for?(_), do: false
end
