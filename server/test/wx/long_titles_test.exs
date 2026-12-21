defmodule Wx.LongTitlesTest do
  @moduledoc """
  A title that's too long ends at the last word that fits, and the rest goes at the top of the
  to-do's page, so nothing typed is lost. The same cases as WxCore (fixtures/long_titles.json).
  """
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers

  @fixture Path.expand("../../../fixtures/long_titles.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "every case: where the title ends and what's left" do
    for c <- @fixture["cases"] do
      assert Wx.Task.split_title(c["title"], @fixture["max"]) == {c["fit"], c["rest"]}, c["name"]
    end
  end

  test "a title that fits stays whole, at the real limit" do
    title = String.duplicate("a", Wx.Task.max_title())
    assert Wx.Task.split_title(title) == {title, nil}
  end

  # 40 words of 6 letters and a space: 280 characters.
  @long Enum.map_join(1..40, " ", &"word#{String.pad_leading(Integer.to_string(&1), 2, "0")}")

  defp page_text(ann, task_id), do: Wx.Pages.for_task(ann, task_id).plain_text

  defp sign_in(conn, user), do: conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(user, "Web"))

  setup %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Trip")
    %{conn: sign_in(conn, ann), ann: ann, list: list}
  end

  test "the web's add field keeps the rest on the page", %{conn: conn, ann: ann, list: list} do
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}")
    view |> element("#add-form") |> render_submit(%{"title" => @long})
    task = Wx.Repo.get_by!(Wx.Task, list_id: list.id)
    {fit, rest} = Wx.Task.split_title(@long)
    assert task.title == fit
    assert String.length(fit) <= 255 and String.ends_with?(fit, "word36")
    assert rest == "word37 word38 word39 word40"
    assert page_text(ann, task.id) == rest
  end

  test "renaming on the web puts the rest above what the page had", %{conn: conn, ann: ann, list: list} do
    task = task!(ann, list, "Short")
    {:ok, _} = Wx.Pages.write_at_end(ann, task.id, "Notes from before")
    {:ok, view, _} = live(conn, "/app/lists/#{list.id}?task=#{task.id}")
    view |> element("form.wx-title-form") |> render_submit(%{"title" => @long})
    assert Wx.Repo.get!(Wx.Task, task.id).title == elem(Wx.Task.split_title(@long), 0)
    assert page_text(ann, task.id) =~ ~r/\Aword37 word38 word39 word40\s+Notes from before\z/
  end

  test "an assistant's add_task keeps the rest on the page", %{ann: ann, list: list} do
    {:ok, %{added: added}} = Wx.MCP.call("add_task", %{"list" => list.id, "title" => @long, "literal" => true}, ann)
    assert added.title == elem(Wx.Task.split_title(@long), 0)
    assert page_text(ann, added.id) == "word37 word38 word39 word40"
  end
end
