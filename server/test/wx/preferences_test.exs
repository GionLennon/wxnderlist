defmodule Wx.PreferencesTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Preferences, UUIDv7}

  test "a personal sort bumps only its owner" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Groceries")
    share!(ann, list, bob)
    watched = Enum.map([list, ann, bob, root!(ann), root!(bob)], &reload/1)
    [list, ann, bob, ann_root, _bob_root] = watched

    pref =
      assert_bumped(watched, [bob, root!(bob)] |> Enum.map(&reload/1), fn ->
        {:ok, %{value: pref}} =
          Preferences.create(bob, %{"id" => UUIDv7.generate(), "list_id" => list.id, "sort" => "alpha"})

        pref
      end)

    assert pref.sort == "alpha"
    _ = {ann, ann_root}

    {:ok, %{value: pref}} =
      Preferences.update(bob, pref.id, %{"revision" => pref.revision, "sort" => "manual", "manual_order" => [UUIDv7.generate()]})

    assert pref.sort == "manual"
    assert [%{id: id}] = Preferences.for_user(bob)
    assert id == pref.id
    assert Preferences.for_user(ann) == []
  end

  test "you need to see a list to have a preference for it, and only yours can be edited" do
    ann = user!("ann")
    bob = user!("bob")
    list = list!(ann, "Private")

    assert {:error, :not_found} =
             Preferences.create(bob, %{"id" => UUIDv7.generate(), "list_id" => list.id, "sort" => "alpha"})

    {:ok, %{value: pref}} = Preferences.create(ann, %{"id" => UUIDv7.generate(), "list_id" => list.id, "sort" => "recent"})
    assert {:error, :not_found} = Preferences.update(bob, pref.id, %{"revision" => pref.revision, "sort" => "alpha"})
    assert {:error, {:invalid, _}} = Preferences.update(ann, pref.id, %{"revision" => pref.revision, "sort" => "sideways"})
  end
end
