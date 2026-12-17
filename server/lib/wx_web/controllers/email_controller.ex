defmodule WxWeb.EmailController do
  @moduledoc """
  The link in the "add this email" message (Wx.UserEmails). Opening it (a GET, which
  mail scanners do too) only shows a page; the button on it confirms (a POST, with the
  page's forgery token), and only for someone signed in as the account that asked.
  Signed out, it's sign in first, then back here.
  """
  use WxWeb, :controller

  plug :put_layout, false
  plug WxWeb.ConfirmPage

  def show(conn, %{"token" => token}) do
    with {:ok, user_id, email} <- Wx.UserEmails.peek(token) do
      case conn.assigns.current_user do
        nil ->
          conn |> put_session(:confirm_to, "/account/emails/" <> token) |> put_flash(:info, gettext("Sign in to the account that asked to add %{email}.", email: email)) |> redirect(to: "/sign_in")

        %{id: ^user_id} = user ->
          conn
          |> delete_session(:confirm_to)
          |> WxWeb.ConfirmPage.render(
            id: "confirm-email",
            title: gettext("Add %{email}?", email: email),
            text: gettext("It's added to your account (%{email}): then it signs you in too, and invitations sent to it find you.", email: user.email),
            action: "/account/emails/" <> token,
            button: gettext("Add %{email}", email: email)
          )

        _other ->
          WxWeb.ConfirmPage.problem(conn, gettext("This link is for another account. Sign in to the account that asked for it, then open the link again."))
      end
    else
      {:error, {:invalid, message}} -> WxWeb.ConfirmPage.problem(conn, message)
    end
  end

  def confirm(conn, %{"token" => token}) do
    case conn.assigns.current_user && Wx.UserEmails.confirm(conn.assigns.current_user, token) do
      nil ->
        redirect(conn, to: "/account/emails/" <> token)

      {:ok, _user, email} ->
        conn |> put_flash(:info, "#{email} is on your account now: it signs you in, and invitations to it find you.") |> redirect(to: "/app/settings/account")

      {:error, {:invalid, message}} ->
        conn |> put_flash(:error, message) |> redirect(to: "/app/settings/account")
    end
  end
end
