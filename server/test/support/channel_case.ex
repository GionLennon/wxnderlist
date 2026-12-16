defmodule WxWeb.ChannelCase do
  @moduledoc "Test case for channel tests."

  use ExUnit.CaseTemplate

  using do
    quote do
      import Phoenix.ChannelTest
      import WxWeb.ChannelCase
      import Wx.SyncHelpers

      @endpoint WxWeb.Endpoint
    end
  end

  setup tags do
    Wx.DataCase.setup_sandbox(tags)
    :ok
  end
end
