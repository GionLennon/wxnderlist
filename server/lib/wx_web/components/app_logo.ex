defmodule WxWeb.AppLogo do
  @moduledoc """
  A connected app's logo, in the colour of the words it's with (`AppLogo` in the apps). The files
  are in `lib/wx_web/logos`.
  """
  use Phoenix.Component

  @logos (for {name, file} <- [claude: "claude-spark.svg", chatgpt: "openai-blossom.svg"], into: %{} do
            path = Path.join([__DIR__, "..", "logos", file]) |> Path.expand()
            @external_resource path
            svg = File.read!(path)
            [_, box] = Regex.run(~r/viewBox="([^"]+)"/, svg)
            [_, d] = Regex.run(~r/ d="([^"]+)"/, svg)
            {name, {box, d}}
          end)

  @doc "The logo of the app with this name, or nil."
  def of(name) do
    name = String.downcase(name)

    cond do
      name =~ "claude" -> :claude
      name =~ "chatgpt" -> :chatgpt
      true -> nil
    end
  end

  @doc "An app's logo, as large as the font (nothing where we don't have it)."
  attr :name, :string, required: true

  def mark(assigns) do
    case of(assigns.name) do
      nil ->
        ~H""

      logo ->
        {box, d} = @logos[logo]
        assigns = assign(assigns, logo: logo, box: box, d: d)

        ~H"""
        <span class={"wx-logo wx-logo-#{@logo}"} aria-hidden="true"><svg viewBox={@box} fill="currentColor"><path d={@d} /></svg></span>
        """
    end
  end
end
