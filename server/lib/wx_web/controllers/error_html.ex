defmodule WxWeb.ErrorHTML do
  @moduledoc "What a browser sees for an error: the status in words (\"Not Found\")."
  use WxWeb, :html

  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)
end
