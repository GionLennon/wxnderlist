defmodule Wx.Storage.Folder do
  @moduledoc """
  Files in a folder on the server's own disk (`FILES_DIR`), in place of S3-compatible
  storage. For a server on one machine: no storage service, and no address of its own for files.

  Clients do what they do with S3: PUT to a signed address, GET from another. Here they're
  the server's own (`/stored/<token>`, answered by `WxWeb.StoredFiles`). The token says what it's for
  (one key, and exactly how many bytes or under which name) and can't be changed or made by
  anyone else. Upload addresses work for 15 minutes and download ones for an hour.

  A file is written beside its place and moved there when it's whole, so a key has all of its
  bytes or none.
  """
  @behaviour Wx.Storage

  @salt "stored file"
  @upload_expires_in 900
  @download_expires_in 3600

  def folder, do: Application.fetch_env!(:wxnderlist, __MODULE__)[:folder]

  @doc "Makes the folder, and deletes uploads a stopped server left half-written."
  def setup do
    File.mkdir_p!(incoming())
    for name <- File.ls!(incoming()), do: File.rm(Path.join(incoming(), name))
    :ok
  end

  def working?, do: match?({:ok, %{type: :directory, access: :read_write}}, File.stat(folder()))

  @impl true
  def upload_url(key, _content_type, byte_size), do: with({:ok, _} <- path(key), do: {:ok, address({:put, key, byte_size})})

  @impl true
  def download_url(key, filename), do: with({:ok, _} <- path(key), do: {:ok, address({:get, key, filename})})

  defp address(what), do: WxWeb.Endpoint.url() <> "/stored/" <> Phoenix.Token.sign(WxWeb.Endpoint, @salt, what)

  @doc "What an address's token allows: `{:put, key, bytes}` or `{:get, key, filename}`."
  def allowed(token) do
    case Phoenix.Token.verify(WxWeb.Endpoint, @salt, token, max_age: @download_expires_in) do
      # Both kinds carry when they were signed; an upload's time is shorter.
      {:ok, {:put, _, _} = what} -> with({:ok, _} <- Phoenix.Token.verify(WxWeb.Endpoint, @salt, token, max_age: @upload_expires_in), do: {:ok, what})
      {:ok, {:get, _, _} = what} -> {:ok, what}
      _ -> :error
    end
  end

  # Keys are ours (files/<id>, avatars/<person>/<id>), and never lead out of the folder.
  @doc "Where a key's bytes are."
  def path(key) do
    parts = String.split(key, "/")

    if Enum.all?(parts, &(&1 =~ ~r/\A[A-Za-z0-9][A-Za-z0-9._-]*\z/)) and hd(parts) != "incoming",
      do: {:ok, Path.join([folder() | parts])},
      else: {:error, :bad_key}
  end

  @impl true
  def exists?(key), do: match?({:ok, _}, size(key))

  @impl true
  def size(key) do
    with {:ok, path} <- path(key) do
      case File.stat(path) do
        {:ok, %{type: :regular, size: size}} -> {:ok, size}
        {:error, reason} when reason != :enoent -> {:error, reason}
        _ -> {:error, :not_found}
      end
    end
  end

  @impl true
  def delete(key) do
    with {:ok, path} <- path(key) do
      case File.rm(path) do
        {:error, :enoent} -> :ok
        answer -> answer
      end
    end
  end

  @impl true
  def download_to(key, to), do: with({:ok, path} <- path(key), do: File.cp(path, to))

  @impl true
  def upload_from(key, from, _content_type) do
    store(key, fn io -> with({:ok, _} <- :file.copy(String.to_charlist(from), io), do: :ok) end)
  end

  @doc """
  Puts what `write` writes to the open file at the key: all of it, or (when `write` answers
  anything but `:ok`, or the disk does) nothing, and what was there stays.
  """
  def store(key, write) do
    with {:ok, path} <- path(key) do
      part = Path.join(incoming(), Wx.UUIDv7.generate())

      try do
        with :ok <- File.mkdir_p(incoming()),
             :ok <- File.mkdir_p(Path.dirname(path)),
             {:ok, io} <- File.open(part, [:write, :raw, :binary]),
             :ok <- close_after(io, fn -> with(:ok <- write.(io), do: :file.sync(io)) end),
             do: File.rename(part, path)
      after
        File.rm(part)
      end
    end
  end

  defp close_after(io, fun) do
    answer = fun.()
    with :ok <- File.close(io), do: answer
  end

  defp incoming, do: Path.join(folder(), "incoming")
end
