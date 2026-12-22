defmodule WxWeb.ConnectApp do
  @moduledoc """
  The words of Settings ▸ Agents ▸ Connect App: which app, and its three steps. The same on the Mac
  and the iPhone (`ConnectAssistant` in WxCore): fixtures/connect-app.json.
  """

  def title, do: "Connect an app"
  def note, do: "A connected app acts as you, with access to your whole account."

  @doc "The apps with steps: id, name, the page of the app's own where a connector is added (nil for Other), and the steps (title, text)."
  def apps do
    [
      app("claude", "Claude", "Claude", {"Open Claude Connectors", "https://claude.ai/plugins"}, "Add a custom connector and paste the address."),
      app("chatgpt", "ChatGPT", "ChatGPT", {"Open ChatGPT Plugins", "https://chatgpt.com/plugins"}, "Add a custom MCP server and paste the address."),
      app("other", "Other", "your app", nil, "Add a remote MCP server and paste the address.")
    ]
  end

  def app(id), do: Enum.find(apps(), hd(apps()), &(&1.id == id))

  defp app(id, name, called, open, how) do
    subject = if called == "your app", do: "Your app", else: called

    %{
      id: id,
      name: name,
      open: open,
      steps: [
        {"Copy the connector address", nil},
        {"Add Wxnderlist in #{called}", how},
        {"Choose “As me”", "Sign in to Wxnderlist and approve access. #{subject} will appear under Apps acting as you."}
      ]
    }
  end
end
