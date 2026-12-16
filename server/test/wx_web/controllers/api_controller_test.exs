defmodule WxWeb.ApiControllerTest do
  use WxWeb.ConnCase, async: true

  test "dev sign-in, then the same router over HTTP", %{conn: conn} do
    conn = post(conn, "/api/dev/session", %{email: "dee@example.com", name: "Dee"})
    assert %{"token" => token, "user_id" => user_id} = json_response(conn, 200)

    authed = build_conn() |> put_req_header("authorization", "Bearer #{token}")

    assert %{"object" => %{"type" => "user", "id" => ^user_id}} =
             authed |> get("/api/v1/user") |> json_response(200)

    list_id = Wx.UUIDv7.generate()

    assert %{"object" => %{"id" => ^list_id}} =
             authed |> post("/api/v1/lists", %{id: list_id, title: "Trip"}) |> json_response(200)

    assert %{"error" => "conflict"} =
             authed |> put("/api/v1/lists/#{list_id}", %{revision: 99, title: "x"}) |> json_response(409)
  end

  describe "signing in with a code" do
    defp code_for(email) do
      %{"dev_code" => code} = build_conn() |> post("/api/sign_in", %{email: email}) |> json_response(200)
      code
    end

    defp verify(params), do: build_conn() |> post("/api/sign_in/verify", params) |> json_response(200)

    test "a new account says so, with its guessed name; renaming it is the usual user update; next time it isn't new" do
      assert %{"token" => token, "user_id" => id, "new_user" => true, "new_account" => true, "name" => "Pat Lee"} =
               verify(%{email: "pat.lee@example.com", code: code_for("pat.lee@example.com"), device: "iPhone"})

      authed = build_conn() |> put_req_header("authorization", "Bearer #{token}")
      %{"object" => %{"revision" => revision}} = authed |> get("/api/v1/user") |> json_response(200)
      assert %{"object" => %{"name" => "Pat Lee"}} = authed |> put("/api/v1/users/#{id}", %{revision: revision, name: "Pat Lee"}) |> json_response(200)

      assert %{"user_id" => ^id, "new_user" => false, "new_account" => false, "name" => "Pat Lee"} =
               verify(%{email: "pat.lee@example.com", code: code_for("pat.lee@example.com")})
    end

    test "an older build's name still names a new account (and there's nothing to ask)" do
      assert %{"new_user" => true, "new_account" => false, "name" => "Pat"} =
               verify(%{email: "pat@example.com", code: code_for("pat@example.com"), name: "Pat"})
    end
  end

  test "requests without a token are refused", %{conn: conn} do
    assert %{"error" => "unauthorized"} = conn |> get("/api/v1/root") |> json_response(401)
  end
end
