defmodule Wx.Build do
  @moduledoc """
  Which commit this server was built from. The Docker build stores it in
  `WX_GIT_SHA` (`make deploy-staging` and `make deploy-production` pass it in).
  `/_health` and Settings on the web show it.
  """

  @doc "The short commit, like \"585ce43\" (\"585ce43-dirty\" when built with changes that weren't committed), or nil when the build didn't say (a local server)."
  def commit do
    case System.get_env("WX_GIT_SHA") do
      sha when is_binary(sha) and sha != "" -> String.slice(sha, 0, 7) <> if(String.ends_with?(sha, "-dirty"), do: "-dirty", else: "")
      _ -> nil
    end
  end
end
