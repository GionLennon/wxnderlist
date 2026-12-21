defmodule WxWeb.StoredFilesTest do
  @moduledoc "Files in a folder (Wx.Storage.Folder), through its signed addresses. Changes where storage is: not async."
  use WxWeb.ConnCase, async: false
  import Wx.SyncHelpers
  alias Wx.Storage.Folder

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    old = Application.fetch_env!(:wxnderlist, Wx.Storage)
    Application.put_env(:wxnderlist, Wx.Storage, adapter: Folder)
    Application.put_env(:wxnderlist, Folder, folder: dir)
    on_exit(fn -> Application.put_env(:wxnderlist, Wx.Storage, old); Application.delete_env(:wxnderlist, Folder) end)
    :ok = Folder.setup()
  end

  defp path_of(url), do: URI.parse(url).path
  defp put_bytes(url, bytes, headers \\ []) do
    conn = Enum.reduce([{"content-type", "text/plain"}, {"content-length", "#{byte_size(bytes)}"}] ++ headers, build_conn(), fn {k, v}, c -> put_req_header(c, k, v) end)
    put(conn, path_of(url), bytes)
  end
  defp get_file(url), do: build_conn() |> get(path_of(url))
  defp left_over(dir), do: File.ls!(Path.join(dir, "incoming"))

  test "attaching a file, from its address to its download", %{tmp_dir: dir} do
    ann = user!("ann")
    task = task!(ann, list!(ann, "Trip"), "Book it")
    id = Wx.UUIDv7.generate()
    {:ok, %{upload_url: url, object: file}} = Wx.Api.Router.request("POST", "files", %{"id" => id, "task_id" => task.id, "name" => "Über \"plan\"\r\n.html", "content_type" => "text/html", "byte_size" => 17}, ann)
    assert url =~ WxWeb.Endpoint.url() <> "/stored/"

    ready = fn -> Wx.Api.Router.request("PUT", "files/#{id}", %{"revision" => file.revision, "state" => "ready"}, ann) end
    assert {:error, _, _} = ready.()
    assert put_bytes(url, "<script></script>").status == 200
    assert {:ok, _} = ready.()
    assert File.read!(Path.join([dir, "files", id])) == "<script></script>"
    assert left_over(dir) == []

    {:ok, %{url: url}} = Wx.Files.download(ann, id)
    conn = get_file(url)
    assert response(conn, 200) == "<script></script>"
    # Someone's file at the app's own address is never a page.
    assert get_resp_header(conn, "content-type") == ["application/octet-stream"]
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    assert get_resp_header(conn, "content-security-policy") == ["sandbox; default-src 'none'"]
    assert [~s(attachment; filename="_ber _plan___.html"; filename*=UTF-8''%C3%9Cber%20%22plan%22%0D%0A.html)] = get_resp_header(conn, "content-disposition")
  end

  test "an address takes exactly its bytes, for its own key, and only to upload", %{tmp_dir: dir} do
    {:ok, url} = Wx.Storage.upload_url("files/x", "text/plain", 5)
    for wrong <- ["", "four", "sixsix"], do: assert(put_bytes(url, wrong).status == 400)
    # A length that isn't what arrives.
    conn = build_conn() |> put_req_header("content-type", "text/plain") |> put_req_header("content-length", "5")
    for wrong <- ["four", "sixsix"], do: assert(put(conn, path_of(url), wrong).status == 400)
    refute Wx.Storage.exists?("files/x")
    assert left_over(dir) == []

    assert get_file(url).status == 403
    assert put_bytes(url, "12345").status == 200
    assert {:ok, 5} = Wx.Storage.size("files/x")

    {:ok, down} = Wx.Storage.download_url("files/x", "x.txt")
    assert put_bytes(down, "54321").status == 403
    assert response(get_file(down), 200) == "12345"
    assert build_conn() |> delete(path_of(down)) |> response(405)
  end

  test "a changed, made-up or old token is refused" do
    sign = fn what, ago -> Phoenix.Token.sign(WxWeb.Endpoint, "stored file", what, signed_at: System.system_time(:second) - ago) end
    :ok = Folder.store("files/x", &:file.write(&1, "12345"))

    for token <- ["nope", sign.({:get, "files/x", "x"}, 0) <> "x", Phoenix.Token.sign(WxWeb.Endpoint, "something else", {:get, "files/x", "x"}), sign.({:get, "files/x", "x"}, 3700)], do: assert(build_conn() |> get("/stored/#{token}") |> response(403))

    assert build_conn() |> get("/stored/#{sign.({:get, "files/x", "x"}, 3500)}") |> response(200)
    assert put_bytes("/stored/" <> sign.({:put, "files/x", 1}, 1000), "1").status == 403
    assert put_bytes("/stored/" <> sign.({:put, "files/x", 1}, 800), "1").status == 200
  end

  test "a key never leads out of the folder", %{tmp_dir: dir} do
    for key <- ["../x", "files/../../x", "/etc/passwd", "files//x", "files/.hidden", "incoming/x", "", "files/x\0", "files/x\n"] do
      assert {:error, :bad_key} = Folder.path(key), inspect(key)
      assert {:error, :bad_key} = Wx.Storage.upload_url(key, "text/plain", 1)
      assert {:error, :bad_key} = Wx.Storage.delete(key)
    end

    assert Folder.path("avatars/a/b") == {:ok, Path.join(dir, "avatars/a/b")}
  end

  test "what storage does for backups and deleting, and a write that fails leaves what was there", %{tmp_dir: dir} do
    from = Path.join(dir, "from")
    File.write!(from, "whole")
    assert :ok = Wx.Storage.upload_from("files/a", from, "text/plain")
    assert :ok = Wx.Storage.download_to("files/a", Path.join(dir, "to"))
    assert File.read!(Path.join(dir, "to")) == "whole"

    assert {:error, :enospc} = Folder.store("files/a", fn io -> :file.write(io, "ha") && {:error, :enospc} end)
    assert File.read!(Path.join(dir, "files/a")) == "whole"
    assert left_over(dir) == []

    assert :ok = Wx.Storage.delete("files/a")
    assert :ok = Wx.Storage.delete("files/a")
    assert {:error, :not_found} = Wx.Storage.size("files/a")
    assert Wx.Storage.working?()

    # A server that stopped in the middle of an upload.
    File.write!(Path.join(dir, "incoming/half"), "ha")
    Folder.setup()
    assert left_over(dir) == []
  end

  test "pictures say what they are, and the web app's other names may upload" do
    :ok = Folder.store("avatars/a/b", &:file.write(&1, <<0x89, "PNG", 13, 10, 26, 10, 0, 0, 0, 0>>))
    {:ok, url} = Wx.Storage.download_url("avatars/a/b", "Ann.jpg")
    assert get_resp_header(get_file(url), "content-type") == ["image/png"]

    [ours | _] = Wx.Release.storage_cors_origins()
    ask = fn origin -> build_conn() |> put_req_header("origin", origin) |> options(path_of(url)) |> get_resp_header("access-control-allow-origin") end
    assert ask.(ours) == [ours]
    assert ask.("https://example.com") == []
  end

  test "there's no such address on a server with other storage" do
    {:ok, url} = Wx.Storage.upload_url("files/x", "text/plain", 1)
    Application.put_env(:wxnderlist, Wx.Storage, adapter: Wx.Storage.Memory)
    assert get_file(url).status == 404
    assert put_bytes(url, "1").status == 404
  end
end
