defmodule Wx.NotesTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Automerge, Notes, Repo}

  setup do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Trip")
    share!(ann, list, bob)
    %{ann: ann, bob: bob, task: task!(ann, list, "Pack")}
  end

  test "the server adds, edits and checks notes as Automerge documents", %{ann: ann, task: task} do
    {:ok, note} = Notes.add(ann, task.id, "- [ ] passport\n- [ ] charger")
    assert note.checklist_total == 2

    {:ok, note} = Notes.set_checked(ann, note.id, 2, true)
    assert note.plain_text == "- [ ] passport\n- [x] charger"
    assert note.checklist_done == 1

    {:ok, note} = Notes.set_text(ann, note.id, "Bring:\n- [ ] passport\n- [x] charger")
    saved = Repo.get!(Wx.Note, note.id)
    assert Automerge.text(saved.body) == "Bring:\n- [ ] passport\n- [x] charger"
  end

  test "a save that loses a race merges with the other edit instead of overwriting it", %{ann: ann, bob: bob, task: task} do
    {:ok, note} = Notes.add(ann, task.id, "passport\ncharger")
    stale = Repo.get!(Wx.Note, note.id)

    # Bob's app saves first (a client edit: his own Automerge change).
    bob_body = Automerge.set_text(stale.body, "passport\ncharger\nsunglasses")
    {:ok, _} =
      Wx.Api.Router.call("PUT", "notes/#{note.id}", Automerge.projections("passport\ncharger\nsunglasses") |> Map.merge(%{"revision" => stale.revision, "body" => Base.encode64(bob_body)}), bob)

    # The server, holding the stale copy, edits the first line: 409, merge, retry.
    {:ok, merged} = Notes.edit_from(ann, stale, fn _ -> "Passport!\ncharger" end)
    assert merged.plain_text == "Passport!\ncharger\nsunglasses"
  end

  test "only people who can see the note can edit it", %{task: task, ann: ann} do
    {:ok, note} = Notes.add(ann, task.id, "secret")
    eve = user!("eve")
    assert {:error, _} = Notes.set_text(eve, note.id, "hacked")
  end
end
