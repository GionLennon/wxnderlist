defmodule Wx.QRCode do
  @moduledoc "A QR code as SVG, made here (the eqrcode library): what's in it never leaves the server."

  def svg(text), do: text |> EQRCode.encode() |> EQRCode.svg(viewbox: true) |> String.replace(~r/^<\?xml[^>]*\?>\s*/, "")
end
