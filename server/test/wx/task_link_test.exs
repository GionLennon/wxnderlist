defmodule Wx.TaskLinkTest do
  use ExUnit.Case, async: true

  @vectors Path.expand("../../../fixtures/task_links.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "builds what Copy Link copies (fixtures/task_links.json)" do
    for %{"id" => id, "link" => link, "web_path" => path} <- @vectors["build"] do
      assert Wx.TaskLink.link(id) == link
      assert Wx.TaskLink.web_path(id) == path
      assert Wx.TaskLink.id(link) == id
    end
  end

  test "reads links, web addresses and ids; nothing else (fixtures/task_links.json)" do
    for %{"input" => input, "id" => id} <- @vectors["parse"] do
      assert Wx.TaskLink.id(input) == id, inspect(input)
    end

    assert Wx.TaskLink.id(nil) == nil
  end
end
