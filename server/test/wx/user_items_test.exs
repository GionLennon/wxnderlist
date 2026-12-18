defmodule Wx.UserItemsTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{UserItems, UUIDv7}

  test "settings: create, update, one per key, only known keys, only yours" do
    ann = user!("ann")
    bob = user!("bob")
    params = %{"id" => UUIDv7.generate(), "key" => "badge", "value" => "inbox"}

    watched = [reload(ann), root!(ann), reload(bob), root!(bob)]
    [_, _, _, _] = watched

    {:ok, %{value: setting}} = UserItems.create(ann, :setting, params)
    assert setting.value == "inbox"
    assert root!(bob).revision == Enum.at(watched, 3).revision

    {:ok, %{value: updated}} = UserItems.update(ann, :setting, setting.id, %{"revision" => setting.revision, "value" => "off"})
    assert updated.value == "off"

    assert {:error, {:invalid, _}} = UserItems.create(ann, :setting, %{"id" => UUIDv7.generate(), "key" => "badge", "value" => "x"})
    assert {:error, {:invalid, _}} = UserItems.create(ann, :setting, %{"id" => UUIDv7.generate(), "key" => "nope", "value" => "x"})
    assert {:error, :not_found} = UserItems.update(bob, :setting, setting.id, %{"revision" => updated.revision, "value" => "x"})
    assert [%{key: "badge"}] = UserItems.list(ann, :setting)
    assert UserItems.list(bob, :setting) == []
  end

  test "setting values are checked against fixtures/settings.json" do
    ann = user!("ann")
    create = fn key, value -> UserItems.create(ann, :setting, %{"id" => UUIDv7.generate(), "key" => key, "value" => value}) end

    assert {:ok, _} = create.("smart_list.all", "auto")
    assert {:error, {:invalid, _}} = create.("smart_list.today", "true")
    assert {:error, {:invalid, _}} = create.("sounds", "yes")
    assert {:ok, _} = create.("activity_read_at", "2026-11-27T10:00:00Z")
    assert {:error, {:invalid, _}} = create.("activity_read_at", "yesterday")

    for {key, values} <- Wx.Setting.allowed(), is_list(values), do: assert(is_binary(key) and values != [])
  end

  test "every choice has a label for each value the server accepts" do
    choices = ["new_todo_position", "start_week", "badge", "font", "appearance"] ++ for("smart_list." <> _ = key <- Map.keys(Wx.Setting.allowed()), do: key)

    for key <- choices do
      assert Enum.sort(for {_, value} <- Wx.Setting.options(key), do: value) == Enum.sort(Wx.Setting.allowed()[key]), key
    end
  end
end
