defmodule Wx.SortSidebarTest do
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Folders, Memberships, UUIDv7}

  defp titles(user) do
    for item <- Wx.Web.sidebar(user).items do
      case item do
        {:list, l, _} -> l.title
        {:private_folder, f, lists} -> "#{f.title}: " <> Enum.map_join(lists, ", ", fn {l, _} -> l.title end)
        {:shared_folder, f, _} -> f.title
      end
    end
  end

  test "sorts lists and folders A–Z, and the lists inside private folders" do
    ann = user!("ann")
    for t <- ["work", "Groceries", "list 10", "list 9"], do: list!(ann, t)
    {:ok, %{value: folder}} = Folders.create_private(ann, %{"id" => UUIDv7.generate(), "title" => "Home"})

    for t <- ["Garden", "attic"] do
      m = membership!(ann, list!(ann, t))
      {:ok, _} = Memberships.update(ann, m.id, %{"revision" => m.revision, "private_folder_id" => folder.id})
    end

    :ok = Wx.Web.sort_sidebar(ann)
    assert titles(ann) == ["Groceries", "Home: attic, Garden", "list 9", "list 10", "work"]

    # Sorting again changes nothing (no writes, no revision bumps).
    m = membership!(ann, Wx.Repo.get_by!(Wx.List, title: "work"))
    :ok = Wx.Web.sort_sidebar(ann)
    assert reload(m).revision == m.revision
  end
end
