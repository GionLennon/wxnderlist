defmodule WxWeb.LanguageTest do
  @moduledoc "The web's language: the person's choice, else the browser's, else English (WxWeb.Locale)."
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers

  defp signed_in(user, language), do: build_conn() |> Plug.Test.init_test_session(%{token: Wx.Accounts.issue_token(user, "Web")}) |> put_req_header("accept-language", language)

  defp choose(user, language), do: Wx.Web.api(user, "POST", "settings", %{"id" => Wx.Web.new_id(), "key" => "language", "value" => language})

  test "the sign-in page follows the browser's languages" do
    german = build_conn() |> put_req_header("accept-language", "de-CH,de;q=0.9,en;q=0.8") |> get("/sign_in") |> html_response(200)
    assert german =~ ~s(lang="de") and german =~ "Code per E-Mail senden"

    english = build_conn() |> put_req_header("accept-language", "fr;q=0.9, en;q=0.8") |> get("/sign_in") |> html_response(200)
    assert english =~ ~s(lang="en") and english =~ "Email Me a Code"

    assert build_conn() |> get("/sign_in") |> html_response(200) =~ "Email Me a Code"
  end

  test "the app follows the browser's languages until the person chooses" do
    ann = user!("ann")
    {:ok, _view, html} = live(signed_in(ann, "de"), "/app")
    assert html =~ "Eingang" and html =~ "Neue Liste"

    {:ok, _view, html} = live(signed_in(ann, "en"), "/app")
    assert html =~ "Inbox" and html =~ "New List"
  end

  test "a chosen language wins over the browser's, system follows it again" do
    ann = user!("ann")
    choose(ann, "en")
    {:ok, _view, html} = live(signed_in(ann, "de"), "/app")
    assert html =~ "New List" and not (html =~ "Neue Liste")

    choose_again = Wx.Repo.get_by!(Wx.Setting, user_id: ann.id, key: "language")
    Wx.Web.update(ann, Wx.Setting, "settings", choose_again.id, %{"value" => "de"})
    {:ok, _view, html} = live(signed_in(ann, "en"), "/app")
    assert html =~ "Neue Liste"

    Wx.Web.update(ann, Wx.Setting, "settings", choose_again.id, %{"value" => "system"})
    {:ok, _view, html} = live(signed_in(ann, "de"), "/app")
    assert html =~ "Neue Liste"
  end

  test "choosing a language in Settings shows it at once, and the server accepts only the known ones" do
    ann = user!("ann")
    {:ok, view, _} = live(signed_in(ann, "en"), "/app/settings/general")
    assert render(view) =~ "Language"
    view |> element("#set-language") |> render_change(%{"key" => "language", "value" => "de"})
    assert_redirect(view, "/app/settings/general")
    assert Wx.Web.setting(ann, "language", nil) == "de"
    {:ok, _view, html} = live(signed_in(ann, "en"), "/app/settings/general")
    assert html =~ "Sprache"
    assert html =~ "Woche beginnt am"
    assert html =~ "Oben in der Liste"

    {:ok, _view, html} = live(signed_in(ann, "en"), "/app/settings/account")
    assert html =~ "Deine Daten"
    assert html =~ "Abmelden…"

    assert {:error, _} = Wx.Web.api(ann, "POST", "settings", %{"id" => Wx.Web.new_id(), "key" => "language", "value" => "fr"})
  end
end
