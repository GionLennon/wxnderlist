defmodule WxWeb.RowIndicatorsTest do
  @moduledoc "The web row's right side in fixtures/row_indicators.json's order, the order WxCore's RowIndicator gives the apps."
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest

  @fixture Path.expand("../../../fixtures/row_indicators.json", __DIR__) |> File.read!() |> Jason.decode!()
  @today ~D[2027-01-10]
  # Each indicator's mark in the row's HTML.
  @marks %{
    "assignee" => ~s(class="wx-row-assignee"),
    # No closing quote: Phoenix writes class="wx-date " when it isn't overdue.
    "date" => ~s(class="wx-date),
    "here" => ~s(class="wx-here-capsule"),
    "subtasks" => ~s(class="wx-sub-chip"),
    "links" => ~s(title="Links"),
    "comments" => ~s(title="Comments")
  }

  for c <- @fixture["cases"] do
    test "fixture: #{c["name"]}" do
      c = unquote(Macro.escape(c))
      has = fn k -> Map.get(c["has"], k, false) end
      ann = %Wx.User{id: "u1", name: "Ann Lee", kind: "person"}
      sam = %Wx.User{id: "u2", name: "Sam Ray", kind: "person"}

      task = %Wx.Task{
        id: "t1", list_id: "l1", title: "Milk", kind: "todo", completed: false, starred: false,
        assignee_id: if(has.("assignee"), do: "u1"),
        due_date: if(has.("date"), do: ~D[2027-01-15])
      }

      html =
        render_component(&WxWeb.AppLive.task_row/1,
          task: task, lists: %{}, view: {:list, "l1"}, today: @today, users: %{"u1" => ann, "u2" => sam},
          here: if(has.("here"), do: %{viewers: [%{user: "u2", joined: 0, left: nil}], appeared: 0, vanished: nil}), names: %{"u2" => "Sam Ray"},
          meta: %{subtasks: if(has.("subtasks"), do: {1, 4}, else: {0, 0}), links: if(has.("links"), do: 2, else: 0),
                  comments: if(has.("comments"), do: 3, else: 0), reminder: has.("reminder")}
        )

      shown =
        @marks
        |> Enum.flat_map(fn {name, mark} ->
          case :binary.match(html, mark) do
            {at, _} -> [{at, name}]
            :nomatch -> []
          end
        end)
        |> Enum.sort()
        |> Enum.map(&elem(&1, 1))

      assert shown == c["shows"], c["name"]
    end
  end

  # The date's place (WxCore TaskRowContent.dateMarks): the due label, then a bell for my reminder,
  # then a repeat icon; on a done to-do none of it.
  test "a bell and a repeat icon follow the due label" do
    row = fn task, reminder ->
      render_component(&WxWeb.AppLive.task_row/1,
        task: struct(%Wx.Task{id: "t1", list_id: "l1", title: "Milk", kind: "todo", completed: false, starred: false}, task),
        lists: %{}, view: {:list, "l1"}, today: @today, users: %{}, here: nil, names: %{},
        meta: %{subtasks: {0, 0}, links: 0, comments: 0, reminder: reminder})
    end

    html = row.(%{due_date: ~D[2027-01-11], recurrence_type: "week"}, true)
    {label, _} = :binary.match(html, "Tomorrow")
    {bell, _} = :binary.match(html, "hero-bell")
    {again, _} = :binary.match(html, "hero-arrow-path-rounded-square")
    assert label < bell and bell < again
    assert html =~ ~s(aria-label="Tomorrow, reminder, repeats")

    undated = row.(%{}, true)
    assert undated =~ "hero-bell" and undated =~ ~s(aria-label="reminder")
    refute row.(%{due_date: ~D[2027-01-11]}, false) =~ "hero-bell"
    refute row.(%{due_date: ~D[2027-01-11], recurrence_type: "week", completed: true}, true) =~ "wx-date"
  end
end
