defmodule WxWeb.ShoppingAmountsTest do
  use WxWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Wx.SyncHelpers
  alias Wx.Repo

  defp sign_in(conn, user) do
    conn |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(user, "Web"))
  end

  setup do
    ann = user!("ann")
    list = ann |> list!("Groceries") |> Ecto.Changeset.change(shopping: true) |> Repo.update!()
    %{ann: ann, list: list}
  end

  defp mcp(ann, name, args) do
    {:ok, reply} = Wx.MCP.call(name, args, ann)
    reply
  end

  defp complete!(id), do: Wx.Task |> Repo.get!(id) |> Ecto.Changeset.change(completed: true) |> Repo.update!()

  test "MCP takes the amount out of the title, adds up an open one, replaces a ticked one", %{ann: ann} do
    %{added: %{id: id, title: "Butter", amount: "250 g"}} = mcp(ann, "add_task", %{"list" => "Groceries", "title" => "250g Butter"})
    %{added: %{id: ^id, amount: "550 g"}, reused: "open"} = mcp(ann, "add_task", %{"list" => "Groceries", "title" => "Butter", "amount" => "300 g"})
    complete!(id)
    %{added: %{id: ^id, amount: "100 g"}, reused: "back"} = mcp(ann, "add_task", %{"list" => "Groceries", "title" => "Butter 100 g"})
    complete!(id)
    back = mcp(ann, "add_task", %{"list" => "Groceries", "title" => "Butter"})
    refute Map.has_key?(back.added, :amount)
  end

  test "literal keeps the title, a given amount still counts; update_task changes it", %{ann: ann} do
    %{added: %{title: "2 Eier"}} = mcp(ann, "add_task", %{"list" => "Groceries", "title" => "2 Eier", "literal" => true})
    %{added: %{id: id, title: "Mehl", amount: "500 g"}} = mcp(ann, "add_task", %{"list" => "Groceries", "title" => "Mehl", "amount" => "500 g", "literal" => true})
    %{updated: %{amount: "1 kg"}} = mcp(ann, "update_task", %{"task" => id, "amount" => "1 kg"})
    %{updated: cleared} = mcp(ann, "update_task", %{"task" => id, "amount" => "none"})
    refute Map.has_key?(cleared, :amount)
  end

  test "an ordinary list keeps the title", %{ann: ann} do
    list!(ann, "Home")
    %{added: added} = mcp(ann, "add_task", %{"list" => "Home", "title" => "2 Stühle"})
    assert added.title == "2 Stühle"
    assert Repo.get!(Wx.Task, added.id).amount == nil
  end

  test "the web add field shows the amount beside the name and adds it up", %{conn: conn, ann: ann, list: list} do
    {:ok, view, _} = conn |> sign_in(ann) |> live("/app/lists/#{list.id}")
    view |> form("#add-form", %{"title" => "Milch 1 l"}) |> render_submit()
    assert has_element?(view, ".wx-amount", "1 l")
    view |> form("#add-form", %{"title" => "5 dl Milch"}) |> render_submit()
    assert has_element?(view, ".wx-amount", "1.5 l")
    assert [%{title: "Milch", amount: "1.5 l"}] = Repo.all(Wx.Task)
  end
end
