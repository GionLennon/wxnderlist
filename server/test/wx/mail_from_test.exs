defmodule Wx.MailFromTest do
  @moduledoc "Who a deployed server's emails come from (config/runtime.exs)."
  # Not async: it changes the environment.
  use ExUnit.Case, async: false

  @needed %{
    "DATABASE_URL" => "ecto://u:p@localhost/d", "SECRET_KEY_BASE" => String.duplicate("x", 64),
    "STORAGE_BUCKET" => "b", "STORAGE_ACCESS_KEY_ID" => "k", "STORAGE_SECRET_ACCESS_KEY" => "s", "STORAGE_HOST" => "h",
    "POSTMARK_API_KEY" => nil, "CLOUDFLARE_EMAIL_TOKEN" => nil, "CLOUDFLARE_ACCOUNT_ID" => nil,
    "SMTP_HOST" => nil, "SMTP_PORT" => nil, "SMTP_USERNAME" => nil, "SMTP_PASSWORD" => nil, "SMTP_TLS" => nil
  }

  defp mail_from(env), do: config(env)[:mail_from]

  defp config(env) do
    env = Map.merge(@needed, env)
    before = Map.new(env, fn {k, _} -> {k, System.get_env(k)} end)
    System.put_env(env)

    try do
      Config.Reader.read!("config/runtime.exs", env: :prod, target: :host)[:wxnderlist]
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

  test "SMTP_HOST sends through that mail server; blank, as Docker Compose passes it, is unset" do
    settings = %{"PHX_HOST" => "wx.example.org", "SMTP_HOST" => "smtp.example.org", "SMTP_PORT" => "", "SMTP_USERNAME" => "ann", "SMTP_PASSWORD" => "secret"}
    assert %{adapter: Wx.Mailer.SMTP, relay: "smtp.example.org", port: 587, tls: :always, username: "ann"} = Map.new(config(settings)[Wx.Mailer])
    assert config(%{settings | "SMTP_HOST" => ""})[Wx.Mailer][:adapter] == Swoosh.Adapters.Logger
  end

  test "ours set MAIL_FROM themselves" do
    for file <- ["../fly.toml", "../fly.production.toml"] do
      assert File.read!(file) =~ ~r/^\s*MAIL_FROM = "hello@wxnderlist.app"$/m, "#{file} needs its MAIL_FROM"
    end
  end
end
