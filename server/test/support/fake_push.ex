defmodule Wx.Push.Fake do
  @moduledoc """
  The push sender in tests (config/test.exs): off unless a test turns it on
  (`on/0`), and every send goes to the process that turned it on as
  `{:push, device, note}`. Tokens starting "dead" answer `:gone`, as APNs does for
  a device that's been reset; tokens starting "bad0" answer `{:error, :refused}`.
  """
  import Kernel, except: [send: 2]

  def on(owner \\ self()), do: Application.put_env(:wxnderlist, :push_fake_owner, owner)
  def off, do: Application.delete_env(:wxnderlist, :push_fake_owner)

  def configured?, do: is_pid(Application.get_env(:wxnderlist, :push_fake_owner))

  # What APNs would say to a test notification (Wx.Push.test/1).
  def answer(device, note) do
    case send(device, note) do
      :ok -> :ok
      :gone -> {:error, {400, "BadDeviceToken"}}
      {:error, :refused} -> {:error, {403, "InvalidProviderToken"}}
    end
  end

  def send(device, note) do
    Kernel.send(Application.fetch_env!(:wxnderlist, :push_fake_owner), {:push, device, note})
    cond do
      String.starts_with?(device.token, "dead") -> :gone
      String.starts_with?(device.token, "bad0") -> {:error, :refused}
      true -> :ok
    end
  end
end
