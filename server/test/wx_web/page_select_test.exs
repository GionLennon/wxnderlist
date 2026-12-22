defmodule WxWeb.PageSelectTest do
  @moduledoc """
  A selection that spans blocks on a to-do's page on the web (assets/js/page_select.js):
  Copy gives it as Markdown, Delete, Backspace, Cut and typing over it are one write that
  takes out everything in it, the rows of the subtasks, links and files wholly in it too
  (Wx.PageKeys; fixtures/pages.json `keys` and fixtures/page_selection.json).
  The events are sent as the browser sends them.
  """
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.{Pages, Repo}
  alias Wx.Api.Router

  defp sign_in(conn, user) do
    token = Wx.Accounts.issue_token(user, "Web")
    conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, token)
  end

  defp api!(user, method, path, params) do
    {:ok, result} = Router.call(method, path, params, user)
    result.object
  end

  defp subtask!(user, task, title, position),
    do: api!(user, "POST", "subtasks", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "title" => title, "position" => position})

  defp link!(user, task, url), do: api!(user, "POST", "links", %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "url" => url, "position" => "a0"})

  defp blocks(user, task), do: Pages.blocks(Pages.for_task(user, task.id))
  defp text(id, text), do: %{"id" => id, "kind" => "text", "text" => text}
  defp ref(id, kind, row), do: %{"id" => id, "kind" => kind, "ref" => row.id}
  defp at(kind, id, offset), do: %{"kind" => kind, "id" => id, "offset" => offset}
  defp gone?(schema, id), do: Repo.get!(schema, id).deleted_at != nil

  setup %{conn: conn} do
    ann = user!("ann")
    list = list!(ann, "Trip")
    task = task!(ann, list, "Lisbon")
    %{conn: sign_in(conn, ann), ann: ann, task: task, path: "/app/lists/#{list.id}?task=#{task.id}"}
  end

  test "Backspace across a subtask and a link: one write, their rows deleted, the writing joined in the first block",
       %{conn: conn, ann: ann, task: task, path: path} do
    milk = subtask!(ann, task, "Milk", "a0")
    gate = link!(ann, task, "https://example.com/gate")
    {:ok, _} = Pages.create(ann, task.id, [text("b1", "Buy eggs"), ref("s1", "subtask", milk), ref("l1", "link", gate), text("b2", "Oats later\nTomorrow")])
    revision = Pages.for_task(ann, task.id).revision
    {:ok, view, _} = live(conn, path)

    render_hook(view, "page_delete_range", %{"from" => at("text", "b1", 4), "to" => at("text", "b2", 3)})

    # The line the selection ended on joins the first block; the block's lines after it stay its own.
    assert [%{"id" => "b1", "text" => "Buy s later\nTomorrow"}] = blocks(ann, task)
    assert Pages.for_task(ann, task.id).revision == revision + 1
    assert gone?(Wx.Subtask, milk.id) and gone?(Wx.Link, gate.id)
    assert_reply(view, %{focus: "page-text-b1", caret: 4})
  end

  test "a selection ending in a subtask's title keeps the rest of it, renamed", %{conn: conn, ann: ann, task: task, path: path} do
    milk = subtask!(ann, task, "Buy milk", "a0")
    {:ok, _} = Pages.create(ann, task.id, [text("b1", "Intro"), %{"id" => "d1", "kind" => "divider"}, ref("s1", "subtask", milk)])
    {:ok, view, _} = live(conn, path)

    render_hook(view, "page_delete_range", %{"from" => at("text", "b1", 5), "to" => at("subtask", milk.id, 4)})

    assert [%{"id" => "b1", "text" => "Intro"}, %{"id" => "s1", "ref" => ref}] = blocks(ann, task)
    assert ref == milk.id
    assert Repo.get!(Wx.Subtask, milk.id).title == "milk"
    assert_reply(view, %{focus: "page-text-b1", caret: 5})
  end

  test "typing over a selection: the character goes in where it was", %{conn: conn, ann: ann, task: task, path: path} do
    pack = subtask!(ann, task, "Pack", "a0")
    {:ok, _} = Pages.create(ann, task.id, [text("b1", "One"), ref("s1", "subtask", pack), text("b2", "Two")])
    {:ok, view, _} = live(conn, path)

    render_hook(view, "page_delete_range", %{"from" => at("text", "b1", 3), "to" => at("text", "b2", 0), "text" => "x"})

    assert [%{"id" => "b1", "text" => "OnexTwo"}] = blocks(ann, task)
    assert gone?(Wx.Subtask, pack.id)
    assert_reply(view, %{focus: "page-text-b1", caret: 4})
  end

  test "Copy gives the selection as Markdown, the first and last blocks cut to it", %{conn: conn, ann: ann, task: task, path: path} do
    pack = subtask!(ann, task, "Pack", "a0")

    {:ok, _} =
      Pages.create(ann, task.id, [
        Map.put(text("b1", "Title"), "style", "heading"),
        ref("s1", "subtask", pack),
        %{"id" => "d1", "kind" => "divider"},
        Map.put(text("b2", "More **so**"), "marks", [%{"name" => "bold", "start" => 0, "end" => 2}])
      ])

    {:ok, view, _} = live(conn, path)
    render_hook(view, "page_copy_range", %{"from" => at("text", "b1", 3), "to" => at("text", "b2", 2)})
    assert_reply(view, %{markdown: "# le\n\n[ ] Pack\n\n---\n\n**Mo**"})
    # Copying changes nothing.
    assert length(blocks(ann, task)) == 4
  end

  test "Cut: what was selected comes back as Markdown, and it's gone", %{conn: conn, ann: ann, task: task, path: path} do
    {:ok, _} = Pages.create(ann, task.id, [text("b1", "Keep this"), %{"id" => "d1", "kind" => "divider"}, text("b2", "and that")])
    {:ok, view, _} = live(conn, path)

    render_hook(view, "page_delete_range", %{"from" => at("text", "b1", 5), "to" => at("text", "b2", 3), "copy" => true})

    assert_reply(view, %{markdown: "this\n\n---\n\nand", focus: "page-text-b1", caret: 5})
    assert [%{"id" => "b1", "text" => "Keep  that"}] = blocks(ann, task)
  end

  test "the whole page (⌘A twice), with a link no block places yet: all of it goes", %{conn: conn, ann: ann, task: task, path: path} do
    milk = subtask!(ann, task, "Milk", "a0")
    {:ok, _} = Pages.create(ann, task.id, [text("b1", "Intro"), ref("s1", "subtask", milk)])
    gate = link!(ann, task, "https://example.com/gate")
    {:ok, view, _} = live(conn, path)

    render_hook(view, "page_delete_range", %{"from" => at("text", "b1", 0), "to" => at("link", gate.id, 1), "text" => "N"})

    assert [%{"id" => "b1", "text" => "N"}] = blocks(ann, task)
    assert gone?(Wx.Subtask, milk.id) and gone?(Wx.Link, gate.id)
  end

  test "offsets count as the browser counts (UTF-16)", %{conn: conn, ann: ann, task: task, path: path} do
    {:ok, _} = Pages.create(ann, task.id, [text("b1", "a😀b"), %{"id" => "d1", "kind" => "divider"}, text("b2", "cd")])
    {:ok, view, _} = live(conn, path)

    render_hook(view, "page_delete_range", %{"from" => at("text", "b1", 3), "to" => at("text", "b2", 1)})
    assert [%{"id" => "b1", "text" => "a😀d"}] = blocks(ann, task)
  end

  test "a selection whose start isn't on the page changes nothing", %{conn: conn, ann: ann, task: task, path: path} do
    {:ok, _} = Pages.create(ann, task.id, [text("b1", "Intro")])
    {:ok, view, _} = live(conn, path)

    render_hook(view, "page_delete_range", %{"from" => at("text", "nope", 0), "to" => at("text", "b1", 5)})
    assert [%{"id" => "b1", "text" => "Intro"}] = blocks(ann, task)
  end
end
