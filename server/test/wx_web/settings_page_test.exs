defmodule WxWeb.SettingsPageTest do
  @moduledoc "Settings' sections: which there are, where each one is, and the addresses from before there were sections."
  # Not async: the tip jar is read from the environment.
  use WxWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  import Wx.SelfHostedHelpers
  alias WxWeb.SettingsPage

  defp sign_in(user), do: build_conn() |> Plug.Test.init_test_session(%{token: Wx.Accounts.issue_token(user, "Web")})
  defp names(nav), do: for({_, sections} <- nav, s <- sections, do: s.name)

  defp tip_jar do
    System.put_env(%{"TIP_JAR" => "on", "TIP_JAR_STRIPE_COFFEE" => "https://buy.stripe.com/test_coffee"})
    on_exit(fn -> for key <- ~w(TIP_JAR TIP_JAR_STRIPE_COFFEE), do: System.delete_env(key) end)
  end

  test "the sections: a tip jar only where it's on, people and the server only for an admin of a self-hosted server" do
    everyone = ["Account", "Devices & Security", "Notifications", "General", "Smart Lists", "Appearance", "Agents", "Calendar", "Import & Backup", "Blocked People"]
    assert names(SettingsPage.nav(user!("ann"))) == everyone
    self_host()
    assert names(SettingsPage.nav(person!("Ben"))) == everyone
    assert names(SettingsPage.nav(admin!("Ann"))) == everyone ++ ["People", "This Server"]
    tip_jar()
    assert names(SettingsPage.nav(person!("Cat"))) == everyone ++ ["Tip Jar"]
  end

  test "every section opens from the list, is marked there, and has its own title" do
    self_host()
    tip_jar()
    ann = admin!("Ann")

    for {_, sections} <- SettingsPage.nav(ann), s <- sections do
      {:ok, view, html} = live(sign_in(ann), s.path)
      assert html =~ ~s(data-screen="detail")
      assert view |> element("#nav-#{s.key}[aria-current=page]") |> render() =~ ~s(href="#{s.path}")
      assert has_element?(view, "#section-#{s.key} > header h2", s.name)
      assert page_title(view) == s.name <> " · Settings"
      # One main action in a section.
      refute html |> LazyHTML.from_document() |> LazyHTML.query(".wx-section .wx-primary") |> Enum.count() > 1, "#{s.name} has more than one main action"
    end
  end

  test "the old address is the list of sections, with Account beside it" do
    {:ok, view, html} = live(sign_in(user!("ann")), "/app/settings")
    assert html =~ ~s(data-screen="list")
    assert has_element?(view, "#nav-account[aria-current=page]") and has_element?(view, "#profile")
  end

  test "coming back from Stripe: the old address opens the tip jar, which says thank you" do
    conn = sign_in(user!("ann"))
    assert {:ok, _, _} = live(conn, "/app/settings?thanks=1")
    assert {:error, {:live_redirect, %{to: "/app/settings"}}} = live(conn, "/app/settings/tip-jar")
    tip_jar()
    assert {:error, {:live_redirect, %{to: "/app/settings/tip-jar?thanks=1"}}} = live(conn, "/app/settings?thanks=1")
    {:ok, view, _} = live(conn, "/app/settings/tip-jar?thanks=1")
    assert has_element?(view, "#tip-jar", "Thank you!")
  end

  test "what a section showed once goes when you leave it" do
    {:ok, view, _} = live(sign_in(user!("ann")), "/app/settings/devices")
    view |> element("#add-device") |> render_click()
    assert has_element?(view, "#device-link")
    view |> element("#nav-calendar") |> render_click()
    view |> element("#calendar-make") |> render_click()
    assert has_element?(view, "#calendar-url")
    view |> element("#nav-devices") |> render_click()
    refute has_element?(view, "#device-link")
    view |> element("#nav-calendar") |> render_click()
    refute has_element?(view, "#calendar-url")
    assert has_element?(view, "#calendar-on")
  end

  test "every control has a name" do
    ann = user!("ann")

    for {section, path} <- SettingsPage.routes(), section != :tip_jar do
      {:ok, _, html} = live(sign_in(ann), path)
      page = LazyHTML.from_document(html)
      labelled = page |> LazyHTML.query("label[for]") |> LazyHTML.attribute("for")

      for control <- LazyHTML.query(page, ".wx-section :is(input:not([type=hidden]), select)") do
        [id | _] = LazyHTML.attribute(control, "id") ++ [nil]
        in_label = path =~ "account" and LazyHTML.attribute(control, "type") == ["file"]
        assert id in labelled or LazyHTML.attribute(control, "aria-label") != [] or in_label, "no name in #{path}: #{LazyHTML.to_html(control)}"
      end
    end
  end
end
