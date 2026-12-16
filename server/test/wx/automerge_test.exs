defmodule Wx.AutomergeTest do
  use ExUnit.Case, async: true

  alias Wx.Automerge

  @fixtures Path.expand("../../../fixtures/note_bodies.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "new, read, edit" do
    body = Automerge.new_doc("- [ ] milk")
    assert Automerge.text(body) == "- [ ] milk"
    assert body |> Automerge.set_text("- [x] milk\n- [ ] eggs") |> Automerge.text() == "- [x] milk\n- [ ] eggs"
    assert Automerge.text(<<>>) == ""
  end

  test "concurrent edits to one note merge instead of overwriting" do
    base = Automerge.new_doc("milk\neggs")
    ann = Automerge.set_text(base, "oat milk\neggs")
    bob = Automerge.set_text(base, "milk\neggs\nbread")
    merged = Automerge.merge(ann, bob)
    assert Automerge.text(merged) == "oat milk\neggs\nbread"
    assert Automerge.text(Automerge.merge(bob, ann)) == Automerge.text(merged)
  end

  test "reads, edits and merges bodies made by Swift, JavaScript and Elixir" do
    for %{"body" => b64, "text" => text, "made_by" => who} <- @fixtures["bodies"] do
      body = Base.decode64!(b64)
      assert Automerge.text(body) == text, who
      edited = Automerge.set_text(body, text <> "\n- [ ] added on the server")
      # The edit merges back into the original document (same history).
      concurrent = Automerge.set_text(body, "Title\n" <> text)
      assert Automerge.text(Automerge.merge(edited, concurrent)) == "Title\n" <> text <> "\n- [ ] added on the server", who
    end
  end

  test "projections and checklist toggles" do
    text = "Bring:\n- [ ] passport\n- [x] charger"
    assert %{"checklist_total" => 2, "checklist_done" => 1, "checklist" => [%{"text" => "passport", "checked" => false} | _]} = Automerge.projections(text)
    assert Automerge.set_checked(text, 1, true) == "Bring:\n- [x] passport\n- [x] charger"
    assert Automerge.set_checked(text, 2, false) == "Bring:\n- [ ] passport\n- [ ] charger"
  end
end
