defmodule WxWeb.ShoppingAutomationTest do
  @moduledoc """
  Hält fest, was eine Automation ohne KI braucht, die Zutaten in eine Einkaufsliste
  schreibt (z. B. ein `rest_command` in Home Assistant): eine einzelne Anfrage an
  `/mcp` mit Token, ohne `initialize` davor und ohne Sitzung.

  Schlägt hier nach einem Merge etwas fehl, passt die Automation nicht mehr zum
  Server. Dann zuerst den Server oder die Automation anpassen, erst danach ausrollen.
  """
  use WxWeb.ConnCase, async: true

  import Wx.SyncHelpers
  alias Wx.Repo

  # Genau diesen Körper schickt die Automation. Wer ihn hier ändert, muss ihn auch dort ändern.
  # `literal: true`: Zutaten sollen nicht als Datum oder Wiederholung gelesen werden.
  defp body(list, title) do
    Jason.encode!(%{
      jsonrpc: "2.0",
      id: 1,
      method: "tools/call",
      params: %{name: "add_task", arguments: %{list: list, title: title, literal: true}}
    })
  end

  defp send_item(token, list, title) do
    build_conn()
    |> put_req_header("authorization", "Bearer #{token}")
    |> put_req_header("content-type", "application/json")
    |> post("/mcp", body(list, title))
  end

  # Die Automation hakt nur ab, wenn HTTP 200 kommt UND `result.isError` false ist.
  defp added!(token, list, title) do
    assert %{"result" => %{"isError" => false, "structuredContent" => content}} =
             token |> send_item(list, title) |> json_response(200)

    content
  end

  defp complete!(id), do: Wx.Task |> Repo.get!(id) |> Ecto.Changeset.change(completed: true) |> Repo.update!()

  defp titles(list_id) do
    import Ecto.Query, only: [from: 2]
    Repo.all(from t in Wx.Task, where: t.list_id == ^list_id and is_nil(t.deleted_at), select: t.title)
  end

  setup do
    ann = user!("ann")
    list = ann |> list!("Groceries") |> Ecto.Changeset.change(shopping: true) |> Repo.update!()

    # Wie in den Einstellungen: eigener Agent, Liste geteilt, Token «für Skripte».
    {:ok, %{agent: %{id: agent_id}}} = Wx.Agents.create(ann, "Kitchen")
    agent = Repo.get!(Wx.User, agent_id)
    share!(ann, list, agent)
    {:ok, %{token: token}} = Wx.Agents.token(ann, agent_id)

    %{list: list, token: token}
  end

  test "ein neuer Name wird angelegt, der Titel bleibt wie gesendet", %{list: list, token: token} do
    content = added!(token, "Groceries", "Butter")
    assert %{"added" => %{"title" => "Butter", "id" => id}} = content
    assert is_binary(id)
    refute Map.has_key?(content, "reused")

    # Ohne `literal` würde daraus ein Fälligkeitsdatum.
    assert %{"added" => %{"title" => "Brot für morgen", "due_date" => nil}} = added!(token, "Groceries", "Brot für morgen")
    assert Enum.sort(titles(list.id)) == ["Brot für morgen", "Butter"]
  end

  test "ein offener Name wird nicht doppelt angelegt", %{list: list, token: token} do
    %{"added" => %{"id" => id}} = added!(token, "Groceries", "Butter")

    assert %{"added" => %{"id" => ^id}, "reused" => "open"} = added!(token, "Groceries", "butter ")
    assert titles(list.id) == ["Butter"]
  end

  test "ein abgehakter Name kommt zurück", %{list: list, token: token} do
    %{"added" => %{"id" => id}} = added!(token, "Groceries", "Butter")
    complete!(id)

    assert %{"added" => %{"id" => ^id}, "reused" => "back"} = added!(token, "Groceries", "Butter")
    refute Repo.get!(Wx.Task, id).completed
    assert titles(list.id) == ["Butter"]
  end

  test "ein Fehler kommt als HTTP 200 mit isError", %{token: token} do
    assert %{"result" => %{"isError" => true}} =
             token |> send_item("Gibt es nicht", "Butter") |> json_response(200)
  end

  test "ein falsches Token gibt 401 und schreibt nichts", %{list: list} do
    assert "falsch" |> send_item("Groceries", "Butter") |> response(401)
    assert titles(list.id) == []
  end
end
