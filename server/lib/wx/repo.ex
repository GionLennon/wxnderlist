defmodule Wx.Repo do
  use Ecto.Repo,
    otp_app: :wxnderlist,
    adapter: Ecto.Adapters.Postgres
end
