defmodule Wx.PageBlocksTest do
  @moduledoc "Pages match fixtures/pages.json (shared with WxCore): drawing through Wx.PageBlocks, edits through the NIF."
  use ExUnit.Case, async: true

  alias Wx.{Automerge, PageBlocks}

  @fixture Path.expand("../../../fixtures/pages.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "drawing and plain text: every case in the shared fixture" do
    for c <- @fixture["draws"] do
      children = c["children"] || @fixture["children"]
      assert PageBlocks.draw(c["blocks"], children) == c["draw"], c["name"]
      assert PageBlocks.plain_text(c["blocks"], children) == c["plain_text"], c["name"]
    end
  end

  test "the hint shows until something is written: every case in the shared fixture" do
    for c <- @fixture["hints"], do: assert(c["blocks"] |> PageBlocks.draw(c["children"]) |> PageBlocks.hint?() == c["hint"], c["name"])
  end

  test "the document round-trips every block shape in the fixture" do
    for c <- @fixture["draws"] ++ @fixture["edits"] do
      assert c["blocks"] |> Automerge.page_new() |> Automerge.page_blocks() == c["blocks"], c["name"]
    end
  end

  test "find and replace: every case in the shared fixture, the ops through the NIF" do
    for c <- @fixture["replaces"] do
      case PageBlocks.replace(c["blocks"], c["old"], c["new"]) do
        {:ok, ops} ->
          refute c["error"], c["name"]
          assert ops == c["ops"], c["name"]
          assert c["blocks"] |> Automerge.page_new() |> Automerge.page_apply(ops) |> Automerge.page_blocks() == c["result"], c["name"]

        {:error, reason, count} ->
          assert {Atom.to_string(reason), count} == {c["error"], c["count"]}, c["name"]
      end
    end
  end

  test "a page as Markdown, and that Markdown written again: every case in the shared fixture" do
    for c <- @fixture["markdown"] do
      assert PageBlocks.markdown(c["blocks"], c["children"] || @fixture["children"]) == c["markdown"], c["name"]
      assert PageBlocks.written(c["markdown"]) == c["written"], c["name"]
    end
  end

  test "writing at the end of a page, as typing it would turn out: every case in the shared fixture, the ops through the NIF" do
    for c <- @fixture["writes"] do
      assert PageBlocks.written(c["text"]) == c["written"], c["name"]
      counter = :counters.new(1, [])
      new_id = fn -> :counters.add(counter, 1, 1) && "w#{:counters.get(counter, 1)}" end
      unplaced = for u <- c["unplaced"] || [], do: {u["kind"], u["id"]}
      {ops, rows} = PageBlocks.writing(c["text"], c["blocks"], unplaced, new_id)
      assert c["blocks"] |> Automerge.page_new() |> Automerge.page_apply(ops) |> Automerge.page_blocks() == c["result"], c["name"]
      assert rows == c["rows"], c["name"]
    end
  end

  test "edits: every case in the shared fixture, through the NIF" do
    for c <- @fixture["edits"] do
      body = Automerge.page_new(c["blocks"])
      assert body |> Automerge.page_apply(c["ops"]) |> Automerge.page_blocks() == c["result"], c["name"]

      # One op at a time gives the same.
      stepwise = Enum.reduce(c["ops"], body, &Automerge.page_apply(&2, [&1]))
      assert Automerge.page_blocks(stepwise) == c["result"], c["name"]
    end
  end

  test "merges: two copies edited at once draw the same, as each case in the shared fixture says" do
    for c <- @fixture["merges"] do
      base = Automerge.page_new(c["blocks"])
      a = Automerge.page_apply(base, c["a"])
      b = Automerge.page_apply(base, c["b"])
      ab = Automerge.merge(a, b)
      ba = Automerge.merge(b, a)
      assert Automerge.page_blocks(ab) == Automerge.page_blocks(ba), c["name"]
      blocks = ab |> Automerge.page_apply(c["then"] || []) |> Automerge.page_blocks()
      if c["result"], do: assert(blocks == c["result"], c["name"])
      if c["one_of"], do: assert(blocks in c["one_of"], c["name"])
    end
  end

  test "a page saved as a list (before the block map) reads, and its first edit makes the block map" do
    legacy = @fixture["legacy"]
    body = Base.decode64!(legacy["body_base64"])
    assert Automerge.page_blocks(body) == legacy["blocks"]
    assert body |> Automerge.page_apply(legacy["ops"]) |> Automerge.page_blocks() == legacy["result"]
  end

  test "a document without blocks is an empty page; ops on it make the block map" do
    assert Automerge.page_blocks(nil) == []
    assert Automerge.page_blocks("") == []
    assert Automerge.page_blocks(Automerge.new_doc("an old page")) == []

    body = Automerge.page_apply(Automerge.new_doc("old"), [%{"op" => "append", "blocks" => [%{"id" => "b1", "kind" => "text", "text" => "New"}]}])
    assert Automerge.page_blocks(body) == [%{"id" => "b1", "kind" => "text", "text" => "New"}]
  end

  test "edits made from the same document merge: typing in one block while a block moves" do
    base = Automerge.page_new([%{"id" => "b1", "kind" => "text", "text" => "Hello"}, %{"id" => "b2", "kind" => "subtask", "ref" => "s1"}, %{"id" => "b3", "kind" => "text", "text" => "End"}])
    mine = Automerge.page_apply(base, [%{"op" => "set_text", "block" => "b1", "text" => "Hello there"}])
    theirs = Automerge.page_apply(base, [%{"op" => "move", "block" => "b2", "after" => nil}])

    assert Automerge.page_blocks(Automerge.merge(mine, theirs)) == [
             %{"id" => "b2", "kind" => "subtask", "ref" => "s1"},
             %{"id" => "b1", "kind" => "text", "text" => "Hello there"},
             %{"id" => "b3", "kind" => "text", "text" => "End"}
           ]
  end

  test "a remove that joins text moves the joined block's marks with their text" do
    body =
      Automerge.page_new([
        %{"id" => "b1", "kind" => "text", "text" => "Top"},
        %{"id" => "b2", "kind" => "divider"},
        %{"id" => "b3", "kind" => "text", "text" => "Be bold", "marks" => [%{"name" => "bold", "start" => 3, "end" => 7}]}
      ])

    assert Automerge.page_blocks(Automerge.page_apply(body, [%{"op" => "remove", "block" => "b2"}])) == [
             %{"id" => "b1", "kind" => "text", "text" => "Top\nBe bold", "marks" => [%{"name" => "bold", "start" => 7, "end" => 11}]}
           ]
  end

  test "\"[ ] title\" makes a subtask" do
    assert PageBlocks.subtask_line("[ ] Book flights") == {"Book flights", false}
    assert PageBlocks.subtask_line("  [x] Pack ") == {"Pack", true}
    assert PageBlocks.subtask_line("[] Taxi") == {"Taxi", false}
    assert PageBlocks.subtask_line("[ ] ") == nil
    assert PageBlocks.subtask_line("Buy [ ] milk") == nil
  end
end
