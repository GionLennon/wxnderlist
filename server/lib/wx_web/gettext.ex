defmodule WxWeb.Gettext do
  @moduledoc """
  The web's texts, in English (the texts in the code) and German (`priv/gettext/de`).
  Which language a page is in: `WxWeb.Locale`.
  """
  use Gettext.Backend, otp_app: :wxnderlist
end
