defmodule Wx.GroupingTest do
  @moduledoc """
  Group by: the sections a list or smart list shows, and what the pill offers where.
  The same cases as WxCore (fixtures/grouping.json).
  """
  use ExUnit.Case, async: true

  @fixture Path.expand("../../../fixtures/grouping.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "every case in the shared fixture" do
    for c <- @fixture["cases"] do
      items =
        for i <- c["items"] do
          %{id: i["id"], title: i["title"], list: i["list"] || "", list_title: i["list_title"] || "", list_rank: i["list_rank"] || 0,
            due: i["due"], added: i["added"], assignee: i["assignee"], assignee_name: i["assignee_name"], agent: i["agent"] || false, status: i["status"]}
        end

      sections = Wx.Grouping.sections(items, c["by"], c["today"] || @fixture["today"])
      assert (sections && Enum.map(sections, &Tuple.to_list/1)) == c["sections"], c["name"]
    end
  end

  test "what each view offers, and groups by until something's picked" do
    for c <- @fixture["choices"] do
      assert Wx.Grouping.choices(c["smart"]) == c["choices"], inspect(c["smart"])
      assert Wx.Grouping.standard(c["smart"]) == c["standard"], inspect(c["smart"])
    end
  end

  test "an agent's working to-do with nothing from it for a day is quiet" do
    now = ~U[2027-01-15 12:00:00Z]

    for q <- @fixture["quiet"] do
      last = DateTime.add(now, -round(q["hours_since"] * 3600), :second)
      assert Wx.Grouping.section(q["status"], last, now) == q["section"], q["name"]
    end
  end

  test "a pick the view doesn't offer falls back to its standard" do
    assert Wx.Grouping.applied("list", nil) == "none"
    assert Wx.Grouping.applied(nil, "starred") == "list"
    assert Wx.Grouping.applied("none", "starred") == "none"
    assert Wx.Grouping.pill("date") == "By date"
    assert Wx.Grouping.pill("none") == "Group by"
  end
end
