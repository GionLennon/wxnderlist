defmodule Wx.InviteLinksTest do
  @moduledoc "Invite links: the same for lists and shared folders."
  use Wx.DataCase, async: false

  import Wx.SyncHelpers
  alias Wx.Api.Router

  setup do
    ann = user!("ann")
    eve = user!("eve")
    list = list!(ann, "Trip")
    {:ok, %{object: folder}} = Router.call("POST", "shared_folders", %{"id" => Wx.UUIDv7.generate(), "title" => "Family", "membership_id" => Wx.UUIDv7.generate()}, ann)
    {:ok, ann: ann, eve: eve, list: list, folder: folder}
  end

  # Both kinds of target, the same assertions.
  for {kind, key, schema} <- [{"list", "list_id", Wx.ListMembership}, {"shared folder", "shared_folder_id", Wx.FolderMembership}] do
    describe "a #{kind}" do
      defp target(c, "list_id"), do: c.list.id
      defp target(c, "shared_folder_id"), do: c.folder.id

      test "the owner makes a link; anyone signed in joins with its role; joining twice is fine", c do
        id = target(c, unquote(key))
        {:ok, %{link: link}} = Router.call("POST", "invite_links", %{unquote(key) => id, "role" => "commenter"}, c.ann)
        assert link.url =~ "/join/" <> link.token and link.role == "commenter"
        assert {:ok, %{link: %{token: token}}} = Router.call("GET", "invite_links", %{unquote(key) => id}, c.ann)
        assert token == link.token

        {:ok, %{joined: joined}} = Router.call("POST", "invite_links/join", %{"token" => link.token}, c.eve)
        assert joined == %{String.to_atom(unquote(key)) => id}
        m = Repo.one!(from m in unquote(schema), where: field(m, ^String.to_atom(unquote(key))) == ^id and m.user_id == ^c.eve.id)
        assert {m.status, m.role} == {"accepted", "commenter"}
        assert {:ok, %{joined: _}} = Router.call("POST", "invite_links/join", %{"token" => link.token}, c.eve)

        kinds = Wx.Security.events(c.eve) |> Enum.map(& &1.kind)
        assert "joined_by_link" in kinds
        assert "someone_joined_by_link" in Enum.map(Wx.Security.events(c.ann), & &1.kind)
      end

      test "only owners see or make links; turning it off or replacing it kills the old token", c do
        id = target(c, unquote(key))
        assert {:error, 403, _} = Router.call("POST", "invite_links", %{unquote(key) => id}, c.eve)
        assert {:error, 403, _} = Router.call("GET", "invite_links", %{unquote(key) => id}, c.eve)

        {:ok, %{link: first}} = Router.call("POST", "invite_links", %{unquote(key) => id}, c.ann)
        {:ok, %{link: second}} = Router.call("POST", "invite_links", %{unquote(key) => id}, c.ann)
        assert first.token != second.token and second.role == "editor"
        assert {:error, 404, _} = Router.call("POST", "invite_links/join", %{"token" => first.token}, c.eve)

        {:ok, %{link: viewer}} = Router.call("PUT", "invite_links/#{second.id}", %{"role" => "viewer"}, c.ann)
        assert viewer.role == "viewer"
        assert {:error, 422, _} = Router.call("PUT", "invite_links/#{second.id}", %{"role" => "owner"}, c.ann)

        {:ok, _} = Router.call("DELETE", "invite_links/#{second.id}", %{}, c.ann)
        assert {:ok, %{link: nil}} = Router.call("GET", "invite_links", %{unquote(key) => id}, c.ann)
        assert {:error, 404, _} = Router.call("POST", "invite_links/join", %{"token" => second.token}, c.eve)
      end

      test "admins make, change and turn off links, never admin ones; editors can't", c do
        id = target(c, unquote(key))
        path = if unquote(key) == "list_id", do: "list_memberships", else: "folder_memberships"
        join_as = fn user, role ->
          {:ok, %{object: m}} = Router.call("POST", path, %{"id" => Wx.UUIDv7.generate(), unquote(key) => id, "email" => user.email, "role" => role}, c.ann)
          {:ok, _} = Router.call("PUT", "#{path}/#{m.id}", %{"revision" => m.revision, "status" => "accepted"}, user)
        end

        ed = user!("ed")
        join_as.(ed, "editor")
        assert {:error, 403, _} = Router.call("POST", "invite_links", %{unquote(key) => id}, ed)

        join_as.(c.eve, "admin")
        # A link never makes admins (a leaked link shouldn't hand out managing people), for owners or admins.
        assert {:error, 422, _} = Router.call("POST", "invite_links", %{unquote(key) => id, "role" => "admin"}, c.eve)
        assert {:error, 422, _} = Router.call("POST", "invite_links", %{unquote(key) => id, "role" => "admin"}, c.ann)
        {:ok, %{link: link}} = Router.call("POST", "invite_links", %{unquote(key) => id, "role" => "editor"}, c.eve)
        assert link.role == "editor"
        assert {:error, 422, _} = Router.call("PUT", "invite_links/#{link.id}", %{"role" => "admin"}, c.eve)
        assert {:ok, %{link: %{id: same}}} = Router.call("GET", "invite_links", %{unquote(key) => id}, c.ann)
        assert same == link.id

        # Someone joining by an admin's link joins with its role, invited by that admin.
        fay = user!("fay")
        {:ok, _} = Router.call("POST", "invite_links/join", %{"token" => link.token}, fay)
        m = Repo.one!(from m in unquote(schema), where: field(m, ^String.to_atom(unquote(key))) == ^id and m.user_id == ^fay.id)
        assert {m.status, m.role, m.invited_by_id} == {"accepted", "editor", c.eve.id}

        {:ok, %{link: viewer}} = Router.call("PUT", "invite_links/#{link.id}", %{"role" => "viewer"}, c.eve)
        assert viewer.role == "viewer"
        assert {:ok, _} = Router.call("DELETE", "invite_links/#{link.id}", %{}, c.eve)
      end
    end
  end

  test "a pending invitation is accepted by the link; the Inbox and folder lists have none", c do
    {:ok, %{link: link}} = Router.call("POST", "invite_links", %{"list_id" => c.list.id}, c.ann)
    {:ok, _} = Router.call("POST", "list_memberships", %{"id" => Wx.UUIDv7.generate(), "list_id" => c.list.id, "email" => c.eve.email, "role" => "viewer"}, c.ann)
    {:ok, _} = Router.call("POST", "invite_links/join", %{"token" => link.token}, c.eve)
    assert [%{status: "accepted", role: "viewer"}] = Repo.all(from m in Wx.ListMembership, where: m.list_id == ^c.list.id and m.user_id == ^c.eve.id)

    inbox = Repo.get_by!(Wx.List, created_by_id: c.ann.id, is_inbox: true)
    assert {:error, 403, _} = Router.call("POST", "invite_links", %{"list_id" => inbox.id}, c.ann)
  end
end
