defmodule WxWeb.InstallTest do
  @moduledoc "What a browser needs to install the web app: the manifest the page links to, and its icons."
  use WxWeb.ConnCase, async: true

  test "the page links to a manifest that opens the app, and every icon in it is there at its size", %{conn: conn} do
    html = conn |> get("/sign_in") |> html_response(200)
    [_, address] = Regex.run(~r/<link rel="manifest" href="([^"]+)"/, html)

    answer = get(conn, address)
    assert ["application/manifest+json" <> _] = get_resp_header(answer, "content-type")
    manifest = answer |> response(200) |> Jason.decode!()
    assert %{"name" => "Wxnderlist", "start_url" => "/app", "scope" => "/", "display" => "standalone"} = manifest

    for %{"src" => src, "sizes" => sizes} <- manifest["icons"] do
      # A PNG's width and height are in its first bytes.
      <<0x89, "PNG\r\n", 0x1A, "\n", _::binary-size(8), width::32, height::32, _::binary>> = conn |> get(src) |> response(200)
      assert "#{width}x#{height}" == sizes
    end

    # Chrome asks for both sizes; Android cuts the maskable one to its own shape.
    assert Enum.map(manifest["icons"], &{&1["sizes"], &1["purpose"]}) == [{"192x192", nil}, {"512x512", nil}, {"512x512", "maskable"}]
  end
end
