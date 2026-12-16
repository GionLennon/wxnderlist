defmodule Wx.ReleaseTest do
  # Changes the endpoint's config and :hosts for a moment: not async.
  use ExUnit.Case, async: false

  setup do
    endpoint = Application.get_env(:wxnderlist, WxWeb.Endpoint)
    hosts = Application.get_env(:wxnderlist, :hosts)

    on_exit(fn ->
      Application.put_env(:wxnderlist, WxWeb.Endpoint, endpoint)
      if hosts, do: Application.put_env(:wxnderlist, :hosts, hosts), else: Application.delete_env(:wxnderlist, :hosts)
    end)

    put = fn url, hosts ->
      Application.put_env(:wxnderlist, WxWeb.Endpoint, Keyword.put(endpoint, :url, url))
      Application.put_env(:wxnderlist, :hosts, hosts)
    end

    {:ok, put: put}
  end

  test "storage lets the web app's own origins upload: each name, with the scheme and a port that isn't the default", %{put: put} do
    put.([host: "wx.example.com", scheme: "https", port: 443], ["wx.example.com", "todo.example.com"])
    assert Wx.Release.storage_cors_origins() == ["https://wx.example.com", "https://todo.example.com"]

    put.([host: "192.0.2.7", scheme: "http", port: 4000], ["192.0.2.7"])
    assert Wx.Release.storage_cors_origins() == ["http://192.0.2.7:4000"]
  end

  test "with STORAGE_INTERNAL_URL the server reaches storage there, and URLs still name storage's public address" do
    s3 = Application.get_env(:ex_aws, :s3)
    storage = Application.get_env(:wxnderlist, Wx.Storage.S3)
    keys = for k <- [:access_key_id, :secret_access_key], do: {k, Application.get_env(:ex_aws, k)}

    on_exit(fn ->
      if s3, do: Application.put_env(:ex_aws, :s3, s3), else: Application.delete_env(:ex_aws, :s3)
      if storage, do: Application.put_env(:wxnderlist, Wx.Storage.S3, storage), else: Application.delete_env(:wxnderlist, Wx.Storage.S3)
      for {k, v} <- keys, do: if(v, do: Application.put_env(:ex_aws, k, v), else: Application.delete_env(:ex_aws, k))
    end)

    Application.put_env(:ex_aws, :access_key_id, "test-key")
    Application.put_env(:ex_aws, :secret_access_key, "test-secret")
    Application.put_env(:ex_aws, :s3, scheme: "http://", host: "storage", port: 3900, region: "garage")
    Application.put_env(:wxnderlist, Wx.Storage.S3, public_endpoint: [scheme: "https://", host: "files.example.com", port: 443])

    assert ExAws.Config.new(:s3).host == "storage"
    {:ok, put} = Wx.Storage.S3.upload_url("files/x", "text/plain", 5)
    {:ok, get} = Wx.Storage.S3.download_url("files/x", "x.txt")
    for url <- [put, get], do: assert(%URI{scheme: "https", host: "files.example.com", port: 443} = URI.parse(url))
  end
end
