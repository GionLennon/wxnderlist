defmodule Wx.LinksTest do
  @moduledoc "Links on a to-do (web pages, emails): their own objects, synced per list like subtasks."
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.UUIDv7
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Inbox-ish")
    share!(ann, list, bob, "commenter")
    task = task!(ann, list, "Reply to Juno")
    {:ok, ann: ann, bob: bob, list: reload(list), task: task}
  end

  defp link(user, task, params) do
    Router.call("POST", "links", Map.merge(%{"id" => UUIDv7.generate(), "task_id" => task.id, "position" => "a0"}, params), user)
  end

  test "a web page and an email, with what the page said; edit, reorder, delete; the list's revisions list them", c do
    {:ok, %{object: page}} =
      link(c.ann, c.task, %{"url" => " https://example.com/grout ", "title" => "Grout colours", "description" => "Warm greys",
        "image_url" => "https://example.com/g.jpg", "site_name" => "Example"})

    {:ok, %{object: mail}} = link(c.ann, c.task, %{"url" => "message://%3Cabc@example.com%3E", "title" => "Juno: Icons", "position" => "a1"})
    assert page.url == "https://example.com/grout" and page.list_id == c.list.id and page.site_name == "Example"
    assert mail.url == "message://%3Cabc@example.com%3E"

    {:ok, %{object: renamed}} = Router.call("PUT", "links/#{page.id}", %{"revision" => page.revision, "title" => "Grout guide", "position" => "Zz"}, c.ann)
    assert renamed.title == "Grout guide" and renamed.position == "Zz"

    {:ok, %{revisions: revisions}} = Router.call("GET", "links/revisions", %{"list_id" => c.list.id}, c.bob)
    assert Enum.sort(Enum.map(revisions, & &1.id)) == Enum.sort([page.id, mail.id])
    {:ok, %{objects: objects}} = Router.call("GET", "links", %{"task_id" => c.task.id}, c.bob)
    assert length(objects) == 2

    {:ok, _} = Router.call("DELETE", "links/#{mail.id}", %{"revision" => mail.revision}, c.ann)
    {:ok, %{objects: left}} = Router.call("GET", "links", %{"task_id" => c.task.id}, c.ann)
    assert Enum.map(left, & &1.id) == [page.id]
  end

  test "addresses need a scheme and can't be scripts", c do
    assert {:error, 422, _} = link(c.ann, c.task, %{"url" => "example.com"})
    assert {:error, 422, _} = link(c.ann, c.task, %{"url" => "javascript:alert(1)"})
    assert {:error, 422, _} = link(c.ann, c.task, %{"url" => "data:text/html,hi"})
    assert {:error, 422, _} = link(c.ann, c.task, %{"url" => "File:///Applications/Calculator.app"})
    assert {:ok, _} = link(c.ann, c.task, %{"url" => "mailto:juno@example.com"})
  end

  test "a commenter can't add links; history records them", c do
    assert {:error, 403, _} = link(c.bob, c.task, %{"url" => "https://example.com"})
    {:ok, %{object: l}} = link(c.ann, c.task, %{"url" => "https://example.com", "title" => "Example"})
    assert Wx.Repo.exists?(Ecto.Query.from(h in Wx.History.Entry, where: h.entity == "link" and h.entity_id == ^l.id))
  end

  test "duplicating a list copies its links; a backup restores them", c do
    {:ok, _} = link(c.ann, c.task, %{"url" => "https://example.com/a", "title" => "A"})
    {:ok, %{object: copy}} = Router.call("POST", "lists/#{c.list.id}/duplicate", %{"id" => UUIDv7.generate()}, c.ann)
    copied = Wx.Repo.all(Ecto.Query.from(l in Wx.Link, where: l.list_id == ^copy.id))
    assert Enum.map(copied, & &1.title) == ["A"]

    carol = user!("carol")
    {:ok, counts} = Wx.Backup.restore(carol, elem(Wx.Backup.export(c.ann), 1))
    assert counts.web_links >= 2
  end
end
