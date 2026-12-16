defmodule Wx.MailFromTest do
  @moduledoc "Who a deployed server's emails come from (config/runtime.exs)."
  # Not async: it changes the environment.
  use ExUnit.Case, async: false

  @needed %{
    "DATABASE_URL" => "ecto://u:p@localhost/d", "SECRET_KEY_BASE" => String.duplicate("x", 64),
    "STORAGE_BUCKET" => "b", "STORAGE_ACCESS_KEY_ID" => "k", "STORAGE_SECRET_ACCESS_KEY" => "s", "STORAGE_HOST" => "h",
    "POSTMARK_API_KEY" => nil, "CLOUDFLARE_EMAIL_TOKEN" => nil, "CLOUDFLARE_ACCOUNT_ID" => nil
  }

  defp mail_from(env) do
    env = Map.merge(@needed, env)
    before = Map.new(env, fn {k, _} -> {k, System.get_env(k)} end)
    System.put_env(env)

    try do
      Config.Reader.read!("config/runtime.exs", env: :prod, target: :host)[:wxnderlist][:mail_from]
    after
      System.put_env(before)
    end
  end

  test "a self-hosted server without MAIL_FROM sends from its own host, never our domain" do
    for mailer <- [%{}, %{"POSTMARK_API_KEY" => "k"}, %{"CLOUDFLARE_EMAIL_TOKEN" => "t", "CLOUDFLARE_ACCOUNT_ID" => "a"}] do
      assert {"Wxnderlist", "hello@wx.example.org"} = mail_from(Map.merge(mailer, %{"PHX_HOST" => "wx.example.org", "MAIL_FROM" => nil}))
      assert {"Wxnderlist", "hello@wx.example.org"} = mail_from(Map.merge(mailer, %{"PHX_HOST" => "wx.example.org", "MAIL_FROM" => ""}))
    end
  end

  test "MAIL_FROM is used when set" do
    assert {"Wxnderlist", "tasks@example.org"} = mail_from(%{"PHX_HOST" => "wx.example.org", "MAIL_FROM" => "tasks@example.org"})
  end

  test "ours set MAIL_FROM themselves" do
    for file <- ["../fly.toml", "../fly.production.toml"] do
      assert File.read!(file) =~ ~r/^\s*MAIL_FROM = "hello@wxnderlist.app"$/m, "#{file} needs its MAIL_FROM"
    end
  end
end
