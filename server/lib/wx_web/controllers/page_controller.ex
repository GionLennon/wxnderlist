defmodule WxWeb.PageController do
  use WxWeb, :controller

  @doc "The front door: the app when signed in, otherwise sign in."
  def home(conn, _params) do
    redirect(conn, to: if(conn.assigns[:current_user], do: "/app", else: "/sign_in"))
  end
end
