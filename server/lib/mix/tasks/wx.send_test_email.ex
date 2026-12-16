defmodule Mix.Tasks.Wx.SendTestEmail do
  @moduledoc """
  Sends a test email with this machine's mail settings:

      mix wx.send_test_email you@example.com

  In development, mail goes to the dev inbox (/dev/mailbox), not out.

  A deployed server has no Mix: use `bin/staging-test-email -a APP you@example.com` (APP: its Fly app).
  """
  use Mix.Task

  @shortdoc "Send a test email"
  def run([to]) do
    Mix.Task.run("app.start")

    case Wx.Release.send_test_email(to) do
      :ok -> :ok
      {:error, _} -> exit({:shutdown, 1})
    end
  end

  def run(_), do: Mix.raise("usage: mix wx.send_test_email you@example.com")
end
