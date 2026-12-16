defmodule WxWeb.Browser do
  @moduledoc """
  What a browser is called among someone's signed-in devices: "Safari on iPhone". It's read from
  the User-Agent, which anyone can write, so only names from this list come out. Safari on an
  iPad says it's a Mac.
  """

  @browsers [{"Edge", ~r/Edg(e|A|iOS)?\//}, {"Opera", ~r/OPR\/|OPT\//}, {"Firefox", ~r/Firefox\/|FxiOS\//}, {"Chrome", ~r/Chrome\/|CriOS\//}, {"Safari", ~r/Version\/.*Safari\//}]
  @systems [{"iPhone", ~r/iPhone/}, {"iPad", ~r/iPad/}, {"Android", ~r/Android/}, {"Mac", ~r/Macintosh/}, {"Windows", ~r/Windows/}, {"a Chromebook", ~r/CrOS/}, {"Linux", ~r/Linux/}]

  def name(%Plug.Conn{} = conn), do: conn |> Plug.Conn.get_req_header("user-agent") |> List.first() |> name()

  def name(agent) when is_binary(agent) do
    case {find(@browsers, agent), find(@systems, agent)} do
      {nil, _} -> "Web"
      {browser, nil} -> browser
      {browser, system} -> "#{browser} on #{system}"
    end
  end

  def name(_), do: "Web"

  @doc "Whether a device has a name from here."
  def name?(device), do: Enum.any?(@browsers, fn {name, _} -> device == name or String.starts_with?(device, name <> " on ") end)

  defp find(list, agent), do: Enum.find_value(list, fn {name, pattern} -> agent =~ pattern && name end)
end
