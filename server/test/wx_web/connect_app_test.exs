defmodule WxWeb.ConnectAppTest do
  use ExUnit.Case, async: true

  test "says what the Mac and the iPhone say" do
    spec = Path.expand("../../../fixtures/connect-app.json", __DIR__) |> File.read!() |> Jason.decode!()
    assert {WxWeb.ConnectApp.title(), WxWeb.ConnectApp.note()} == {spec["title"], spec["note"]}

    assert Enum.map(WxWeb.ConnectApp.apps(), fn a ->
             %{"id" => a.id, "name" => a.name, "open" => a.open && %{"title" => elem(a.open, 0), "url" => elem(a.open, 1)}, "steps" => Enum.map(a.steps, &Tuple.to_list/1)}
           end) == spec["apps"]
  end
end
