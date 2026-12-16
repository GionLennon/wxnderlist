defmodule WxWeb.FileController do
  @moduledoc "Web downloads: checks the signed-in user can read the file, then redirects to a signed URL."
  use WxWeb, :controller

  @doc "A profile picture (redirect to a signed URL) for someone the signed-in user can see."
  def avatar(conn, %{"id" => id}) do
    with %Wx.User{} = user <- conn.assigns[:current_user],
         {:ok, %{url: url}} <- Wx.Accounts.avatar_url(user, id) do
      conn |> put_resp_header("cache-control", "private, max-age=3000") |> redirect(external: url)
    else
      _ -> conn |> put_status(404) |> text("")
    end
  end

  @doc "Everything, files included, as a backup to restore on another server (Wx.Backup)."
  def backup(conn, _params) do
    case conn.assigns[:current_user] do
      nil ->
        redirect(conn, to: "/sign_in")

      user ->
        case Wx.Backup.export(user) do
          {:ok, zip, missing} ->
            Wx.Security.record(user, :exported)

            try do
              conn
              |> put_resp_content_type("application/zip")
              |> put_resp_header("content-disposition", ~s(attachment; filename="wxnderlist-#{Date.utc_today()}#{missing_name(missing)}.wxbackup"))
              |> send_file(200, zip)
            after
              File.rm(zip)
            end

          {:error, status, %{message: message}} ->
            conn |> put_status(status) |> text(message)
        end
    end
  end

  @doc "Everything the signed-in user can see, as a JSON download."
  def export(conn, _params) do
    case conn.assigns[:current_user] do
      nil ->
        redirect(conn, to: "/sign_in")

      user ->
        Wx.Security.record(user, :exported)

        conn
        |> put_resp_header("content-disposition", ~s(attachment; filename="wxnderlist-export-#{Date.utc_today()}.json"))
        |> json(Wx.Export.for_user(user))
    end
  end

  def show(conn, %{"id" => id}) do
    with %Wx.User{} = user <- conn.assigns[:current_user],
         {:ok, %{url: url}} <- Wx.Files.download(user, id) do
      redirect(conn, external: url)
    else
      nil -> redirect(conn, to: "/sign_in")
      {:error, 409, _} -> conn |> put_status(409) |> text("Still uploading.")
      _ -> conn |> put_status(404) |> text("Not found.")
    end
  end

  # A backup without some files (storage lost them) says so in its name: the browser shows nothing else.
  defp missing_name([]), do: ""
  defp missing_name([_]), do: "-1-file-missing"
  defp missing_name(missing), do: "-#{length(missing)}-files-missing"
end
