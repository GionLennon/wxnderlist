defmodule Wx.Release do
  @moduledoc "Tasks for a release (no Mix): `bin/wxnderlist eval Wx.Release.migrate`."
  @app :wxnderlist

  def migrate do
    Application.ensure_all_started(:ssl)
    Application.load(@app)

    for repo <- Application.fetch_env!(@app, :ecto_repos) do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  @doc """
  Sends a test email to `to` and says how it went. Run it on a running server:
  `bin/self-host test-email you@example.com`, or on Fly `bin/staging-test-email`.
  Locally: `mix wx.send_test_email you@example.com`.
  """
  def send_test_email(to) when is_binary(to) do
    if Wx.Mailer.on?() do
      case to |> Wx.Emails.test() |> Wx.Mailer.send("test") do
        {:ok, _} ->
          IO.puts("Sent a test email to #{to}. #{mail_service()} accepted it. If it doesn't arrive, look in the spam folder.")
          :ok

        {:error, reason} ->
          IO.puts("Couldn't send a test email. #{if smtp?(), do: Wx.Mailer.SMTP.problem(reason), else: mail_problem(reason)}")
          {:error, reason}
      end
    else
      IO.puts("""
      Email isn't set up, so nothing was sent. Put these in .env:
        MAIL_FROM, and POSTMARK_API_KEY
        or MAIL_FROM, CLOUDFLARE_EMAIL_TOKEN and CLOUDFLARE_ACCOUNT_ID
        or MAIL_FROM, SMTP_HOST, SMTP_USERNAME and SMTP_PASSWORD\
      """)

      {:error, :not_set_up}
    end
  end

  defp smtp?, do: Application.get_env(@app, Wx.Mailer)[:adapter] == Wx.Mailer.SMTP

  defp mail_service do
    case Application.get_env(@app, Wx.Mailer)[:adapter] do
      Swoosh.Adapters.Postmark -> "Postmark"
      Wx.Mailer.Cloudflare -> "Cloudflare"
      Wx.Mailer.SMTP -> "The mail server"
      other -> inspect(other)
    end
  end

  @doc false
  def mail_problem({401, _}), do: "#{mail_service()} says the key is wrong."

  def mail_problem({status, body}) when is_integer(status) do
    {_, from} = Application.get_env(@app, :mail_from, {nil, "MAIL_FROM"})

    said =
      case body do
        %{"Message" => message} -> message
        [%{"message" => _} | _] -> Enum.map_join(body, ". ", & &1["message"])
        _ -> "no reason given (#{status})"
      end

    "#{mail_service()} said: #{said}\nEmails are sent from #{from}. The service must allow that address, and the key must be allowed to send."
  end

  def mail_problem(reason) when is_exception(reason), do: "Couldn't reach #{mail_service()}: #{Exception.message(reason)}"
  def mail_problem(reason), do: "#{mail_service()} said: #{inspect(reason)}"

  @doc """
  Sends a test notification to each of a person's devices and says how it went.
  Run it on a running server: `bin/self-host test-push you@example.com`.
  """
  def send_test_push(email) when is_binary(email) do
    user = Wx.Accounts.get_user_by_email(email)

    cond do
      not Wx.Push.enabled?() ->
        IO.puts("Push isn't set up, so nothing was sent. Put APNS_KEY, APNS_KEY_ID, APNS_TEAM_ID and APNS_TOPIC in .env.")

      user == nil ->
        IO.puts("Nobody on this server has the address #{email}.")

      true ->
        case Wx.Push.test(user.id) do
          [] ->
            IO.puts("#{email} has no devices that take notifications. Sign in on the iPhone or Mac app and allow notifications first.")

          results ->
            {sent, refused} = Enum.split_with(results, &match?({_, :ok}, &1))
            devices = "#{length(results)} device#{if length(results) != 1, do: "s"}"
            IO.puts(if refused == [], do: "Sent to #{devices}.", else: "#{length(sent)} of #{devices} got it. Apple refused the others:")
            for {device, {:error, reason}} <- refused, do: IO.puts("#{device_name(device)}: #{push_problem(reason)}")
        end
    end

    :ok
  end

  defp device_name(device), do: "#{if device.platform == "ios", do: "iPhone or iPad", else: "Mac"} (#{device.bundle_id}, #{device.environment})"

  @doc false
  def push_problem({_, reason}) when is_binary(reason) do
    words =
      case reason do
        "BadDeviceToken" -> "the app was signed for the other environment (sandbox or production), or the key doesn't cover this one."
        r when r in ~w(DeviceTokenNotForTopic TopicDisallowed BadTopic) -> "APNS_TOPIC isn't this app's bundle id, or the key belongs to another team."
        "InvalidProviderToken" -> "the key is wrong or was revoked, or APNS_KEY_ID or APNS_TEAM_ID doesn't go with it."
        "ExpiredProviderToken" -> "the key's signature is too old. Check this machine's clock."
        r when r in ~w(Unregistered ExpiredToken) -> "the app was removed, or its notifications were turned off."
        "BadEnvironmentKeyInToken" -> "the key is for the other environment (sandbox or production)."
        _ -> "Apple refused it."
      end

    "#{words} Apple said: #{reason}"
  end

  def push_problem(reason) when is_exception(reason), do: "Couldn't reach Apple: #{Exception.message(reason)}"
  def push_problem(reason), do: "Apple refused it: #{inspect(reason)}"

  @doc """
  Prints a one-time sign-in link to send to someone, for a server without
  email. Run it on a running server:
  `bin/self-host sign-in-link ann@example.com`.
  """
  def sign_in_link(email) when is_binary(email) do
    if Wx.SelfHosted.on?() do
      people(["link", email])
      :ok
    else
      case Wx.SignIn.link_for(email) do
        {:ok, url} -> say_link(email, url)
        {:error, {_, message}} -> IO.puts(message)
      end
    end
  end

  defp say_link(email, url), do: IO.puts("Send this link to #{email}. It can be used once and expires after two days.\n#{url}")

  @people_usage """
  people list [words]                      everyone, or those whose name or email has these words
  people add <email> [--name <name>] [--admin]
  people link <email>                      a new sign-in link
  people admin <email>                     make them an admin
  people member <email>                    make them a member
  people remove <email> --yes              delete their account
  people check                             says so when there's no admin yet\
  """

  @doc """
  A self-hosted server's people from the command line (`Wx.People`), with what was typed as
  data: `["add", "ann@example.com", "--name", "Ann Avery", "--admin"]`. Prints how it went;
  `:ok` or `:error`. `bin/self-host people`, `add`, `admin`, `member` and `remove` run it, through
  `docker compose exec app /app/people …` (bin/container-people).

  Adding an admin who's already there makes them one, so it's safe to run again.
  """
  def people(args) when is_list(args) do
    {options, words, wrong} = OptionParser.parse(args, strict: [name: :string, admin: :boolean, yes: :boolean])

    cond do
      not Wx.SelfHosted.on?() -> trouble("This isn't a self-hosted server (SELF_HOSTED=on).")
      wrong != [] -> trouble("There's no option #{wrong |> hd() |> elem(0)}.\n#{@people_usage}")
      true -> people(words, options)
    end
  end

  defp people(["list" | words], _options) do
    list_people(Enum.join(words, " "), 1)
    say_no_admin()
    :ok
  end

  defp people(["check"], _options), do: say_no_admin()

  defp people(["add", email], options) do
    admin = options[:admin] == true

    case Wx.Accounts.get_user_by_email(email) do
      %Wx.User{} = user when admin ->
        with :ok <- said(Wx.People.set_admin(:command_line, user.id, true), "#{user.name} (#{user.email}) is on this server, and an admin."), do: link(user)

      _ ->
        case Wx.People.add(:command_line, email, options[:name], admin: admin) do
          {:ok, %{person: user, link: url}} ->
            IO.puts("Added #{user.name} (#{user.email}) as #{if admin, do: "an admin", else: "a member"}.")
            say_link(user.email, url)
            say_no_admin()

          error ->
            said(error, nil)
        end
    end
  end

  defp people(["link", email], _options) do
    with {:ok, user} <- on_server(email), :ok <- link(user), do: say_no_admin()
  end

  defp people([role, email], _options) when role in ~w(admin member) do
    with {:ok, user} <- on_server(email) do
      said(Wx.People.set_admin(:command_line, user.id, role == "admin"), "#{user.name} (#{user.email}) is #{if role == "admin", do: "an admin", else: "a member"}.")
    end
  end

  defp people(["remove", email], options) do
    with {:ok, user} <- on_server(email) do
      if options[:yes],
        do: said(Wx.People.remove(:command_line, user.id), "Removed #{user.name} (#{user.email})."),
        else: trouble("This deletes the account of #{user.name} (#{user.email}), with their own lists, to-dos and files. A list they share goes to whoever has been on it longest. It can't be undone. To do it, add --yes.")
    end
  end

  defp people(_, _), do: trouble(String.trim_trailing(@people_usage))

  defp list_people(words, page) do
    {:ok, %{people: people, total: total, pages: pages}} = Wx.People.list(:command_line, search: words, page: page)

    for p <- people do
      active = if p.last_active, do: "active #{Calendar.strftime(p.last_active, "%Y-%m-%d")}", else: "not signed in"
      IO.puts("#{if p.admin, do: "admin ", else: "member"}  #{p.email || "(a guest)"}  #{p.name}  #{active}")
    end

    if page < pages, do: list_people(words, page + 1), else: IO.puts("#{total} #{if total == 1, do: "person", else: "people"}")
  end

  defp on_server(email) do
    case Wx.Accounts.get_user_by_email(email) do
      %Wx.User{kind: "person"} = user -> {:ok, user}
      _ -> trouble("Nobody on this server has the address #{email}. To add them: bin/self-host add #{email}")
    end
  end

  defp link(user) do
    case Wx.People.sign_in_link(:command_line, user.id) do
      {:ok, url} -> say_link(user.email, url)
      error -> said(error, nil)
    end
  end

  # A server from before there were admins, or one just set up.
  defp say_no_admin do
    unless Wx.People.any_admin?(), do: IO.puts("\nThis server has no admin yet, so nobody can add people on the web. To make one: bin/self-host add <your email> --admin")
    :ok
  end

  defp said(:ok, words), do: IO.puts(words)
  defp said({:error, {:invalid, message}}, _), do: trouble(message)
  defp said(_, _), do: trouble("That didn't work. Try again.")

  defp trouble(message) do
    IO.puts(message)
    :error
  end

  @doc """
  Whether storage has every attached file the database names, with its size: prints
  `files 34 missing 0`. `bin/self-host restore` asks it before the server starts, so it reads
  only the columns it needs: the database may still be an older version's.
  """
  def check_files do
    for app <- [:ssl, :ex_aws, :req], do: Application.ensure_all_started(app)
    Application.load(@app)

    {:ok, _, _} =
      Ecto.Migrator.with_repo(Wx.Repo, fn repo ->
        %{rows: files} = repo.query!("SELECT storage_key, byte_size FROM files WHERE state = 'ready' AND deleted_at IS NULL", [], timeout: :infinity)
        IO.puts("files #{length(files)} missing #{Enum.count(files_missing(files))}")
      end)

    :ok
  end

  @doc """
  Copies every attached file and profile picture out of storage into this folder, as
  `Wx.Storage.Folder` keeps them, and prints `files 34 missing 0`. For moving a server that
  keeps files in S3-compatible storage to one that keeps them in a folder (`bin/self-host export`).
  """
  def save_files(folder) do
    for app <- [:ssl, :ex_aws, :req], do: Application.ensure_all_started(app)
    Application.load(@app)

    {:ok, {files, pictures}, _} =
      Ecto.Migrator.with_repo(Wx.Repo, fn repo ->
        %{rows: files} = repo.query!("SELECT storage_key, byte_size FROM files WHERE state = 'ready' AND deleted_at IS NULL", [], timeout: :infinity)
        %{rows: pictures} = repo.query!("SELECT avatar_key, NULL FROM users WHERE avatar_key IS NOT NULL AND deleted_at IS NULL", [], timeout: :infinity)
        {files, pictures}
      end)

    File.mkdir_p!(folder)

    missing =
      (files ++ pictures)
      |> Task.async_stream(fn [key, size] -> save_file(folder, key, size) end, max_concurrency: 8, timeout: :infinity)
      |> Enum.count(&(&1 != {:ok, :ok}))

    IO.puts("files #{length(files) + length(pictures)} missing #{missing}")
    :ok
  end

  # Whole or not at all.
  defp save_file(folder, key, size) do
    to = Path.join(folder, key)
    File.mkdir_p!(Path.dirname(to))

    with :ok <- Wx.Storage.download_to(key, to), {:ok, %{size: there}} when size in [nil, there] <- File.stat(to) do
      :ok
    else
      _ -> File.rm(to) && :missing
    end
  end

  defp files_missing(files) do
    files
    |> Task.async_stream(fn [key, size] -> Wx.Storage.size(key) == {:ok, size} end, max_concurrency: 16, timeout: 60_000, on_timeout: :kill_task)
    |> Enum.reject(&(&1 == {:ok, true}))
  end

  @doc "`bin/self-host backup` made a backup of this many bytes (`Wx.LastBackup`)."
  def backup_made(bytes) do
    Wx.LastBackup.made(bytes)
    :ok
  end

  @doc "`bin/self-host restore` finished: this server has no backup of its own yet."
  def backup_forgotten, do: Wx.LastBackup.forget()

  @doc "Prints when the last backup was and its size, for `bin/self-host status`. A second line when it's time for a new one."
  def last_backup do
    last = Wx.LastBackup.get()
    if last, do: IO.puts("#{Calendar.strftime(last.made_at, "%Y-%m-%d %H:%M UTC")}, #{Wx.Backup.size_text(last.bytes)}"), else: IO.puts("none yet")

    case Wx.LastBackup.state(last) do
      none when none in [:new, :never] -> IO.puts("There's no backup yet. Make one: bin/self-host backup")
      :old -> IO.puts("The last backup is more than a week old. Make one: bin/self-host backup")
      :ok -> :ok
    end
  end

  @doc "Makes the folder for files (FILES_DIR), or creates the storage bucket if it's missing (never touches other buckets)."
  def setup_storage do
    Application.load(@app)
    if Wx.Storage.adapter() == Wx.Storage.Folder, do: Wx.Storage.Folder.setup(), else: setup_bucket()
  end

  defp setup_bucket do
    Application.ensure_all_started(:ex_aws)
    Application.ensure_all_started(:req)
    Application.load(@app)
    bucket = Wx.Storage.bucket()

    case ExAws.S3.head_bucket(bucket) |> ExAws.request() do
      {:ok, _} -> IO.puts("bucket #{bucket} exists")
      _ -> ExAws.S3.put_bucket(bucket, "us-east-1") |> ExAws.request!() && IO.puts("created bucket #{bucket}")
    end

    if System.get_env("STORAGE_CORS") == "on", do: setup_storage_cors(bucket)
  end

  # The web app uploads attachments straight to storage, so the bucket must let this server's
  # pages PUT to it. With STORAGE_CORS=on (compose.yaml) it's set on every start, for
  # PHX_HOST and PHX_OTHER_HOSTS; storage set up by hand (Tigris, R2) keeps its own rules.
  defp setup_storage_cors(bucket) do
    origins = storage_cors_origins()

    rule = %{allowed_origins: origins, allowed_methods: ["GET", "PUT"], allowed_headers: ["*"], exposed_headers: ["ETag"], max_age_seconds: 3600}

    case ExAws.S3.put_bucket_cors(bucket, [rule]) |> ExAws.request() do
      {:ok, _} -> IO.puts("storage lets #{Enum.join(origins, ", ")} upload")
      {:error, reason} -> IO.puts("couldn't set storage's CORS rules: #{inspect(reason)}")
    end
  end

  @doc "The browser origins this server's pages have: PHX_HOST and PHX_OTHER_HOSTS, with its scheme and port."
  def storage_cors_origins do
    url = Application.get_env(@app, WxWeb.Endpoint, [])[:url] || []
    scheme = url[:scheme] || "https"
    port = url[:port]
    suffix = if {scheme, port} in [{"https", 443}, {"http", 80}] or is_nil(port), do: "", else: ":#{port}"
    hosts = Application.get_env(@app, :hosts) || [url[:host] || "localhost"]
    Enum.map(hosts, &"#{scheme}://#{&1}#{suffix}")
  end
end
