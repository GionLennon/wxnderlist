defmodule WxWeb.ErrorJSON do
  @moduledoc "What an API client gets for an error: the status in words (\"Not Found\")."

  def render(template, _assigns), do: %{errors: %{detail: Phoenix.Controller.status_message_from_template(template)}}
end
