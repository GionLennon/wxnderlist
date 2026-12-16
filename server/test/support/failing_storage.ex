defmodule Wx.FailingStorage do
  @moduledoc "Storage that's down: everything answers an error. `with_failing_storage/1` runs a function with it."
  @behaviour Wx.Storage
  @down {:error, :temporarily_unavailable}

  def with_failing_storage(fun) do
    old = Application.fetch_env!(:wxnderlist, Wx.Storage)
    Application.put_env(:wxnderlist, Wx.Storage, adapter: __MODULE__)
    try do
      fun.()
    after
      Application.put_env(:wxnderlist, Wx.Storage, old)
    end
  end

  @impl true
  def upload_url(_, _, _), do: @down
  @impl true
  def download_url(_, _), do: @down
  @impl true
  def exists?(_), do: false
  @impl true
  def size(_), do: @down
  @impl true
  def delete(_), do: @down
  @impl true
  def download_to(_, _), do: @down
  @impl true
  def upload_from(_, _, _), do: @down
end
