defmodule Wx.ListLinkTest do
  use ExUnit.Case, async: true

  @vectors Path.expand("../../../fixtures/list_links.json", __DIR__) |> File.read!() |> Jason.decode!()

  test "builds what Copy Link copies (fixtures/list_links.json)" do
    for %{"id" => id, "link" => link, "web_path" => path} <- @vectors["build"] do
      assert Wx.ListLink.link(id) == link
      assert Wx.ListLink.web_path(id) == path
      assert Wx.ListLink.id(link) == id
    end
  end

  test "reads links, web addresses and ids; nothing else (fixtures/list_links.json)" do
    for %{"input" => input, "id" => id} <- @vectors["parse"], do: assert(Wx.ListLink.id(input) == id, inspect(input))
    assert Wx.ListLink.id(nil) == nil
  end
end
