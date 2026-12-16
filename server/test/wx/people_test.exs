defmodule Wx.PeopleTest do
  use Wx.DataCase, async: false
  import Wx.{SelfHostedHelpers, SyncHelpers}
  alias Wx.{People, Repo, User}

  setup do
    self_host()
    # These tests act as a page of someone signed in on the web, unless they say otherwise.
    People.put_web_session()
    %{ann: admin!("Ann"), ben: person!("Ben")}
  end

  defp log(user), do: user |> Wx.Security.events() |> Enum.map(&Wx.Security.describe/1)
  defp sign_in(person), do: person |> Wx.Accounts.issue_token("Web") |> then(&{&1, Wx.Accounts.user_for_token(&1)})

  describe "who may" do
    test "an admin signed in on the web; nobody else, and nowhere else", %{ann: ann, ben: ben} do
      {:ok, %{agent: agent}} = Wx.Agents.create(ann, "Helper")
      Repo.update_all(Ecto.Query.where(User, id: ^agent.id), set: [server_admin: true])

      doors = [
        &People.list(&1, []),
        &People.get(&1, ben.id),
        &People.add(&1, "cat@example.com", "Cat"),
        &People.sign_in_link(&1, ben.id),
        &People.sign_out(&1, ben.id),
        &People.set_admin(&1, ben.id, true),
        &People.remove(&1, ben.id)
      ]

      # A member, and an agent whatever its row says.
      for by <- [ben, reload(agent)], door <- doors, do: assert({:error, :forbidden} = door.(by))

      # The admin, but not from a web page: an app's token, an assistant, an agent.
      for door <- doors do
        assert {:error, :forbidden} = Task.await(Task.async(fn -> door.(ann) end))
      end

      # An admin's row from before they were made a member isn't proof.
      admin!("Cleo")
      :ok = People.set_admin(:command_line, ann.id, false)
      assert ann.server_admin
      for door <- doors, do: assert({:error, :forbidden} = door.(ann))
      assert reload(ben).deleted_at == nil
      refute Wx.Accounts.get_user_by_email("cat@example.com")
    end

    test "on any other server there are no admins, and not even the command line can", %{ann: ann, ben: ben} do
      Application.put_env(:wxnderlist, :self_hosted, false)
      refute People.admin?(ann)

      for by <- [ann, :command_line] do
        assert {:error, :forbidden} = People.list(by)
        assert {:error, :forbidden} = People.add(by, "cat@example.com", "Cat")
        assert {:error, :forbidden} = People.remove(by, ben.id)
      end

      # And an account is deleted without asking about admins.
      assert :ok = Wx.Accounts.delete_account(ann)
    end
  end

  describe "adding" do
    test "a member, with their Inbox, the welcome list and a link that signs them in once", %{ann: ann} do
      assert {:ok, %{person: cat, link: link}} = People.add(ann, " Cat@Example.com ", "Cat Cole")
      assert cat.email == "cat@example.com" and cat.name == "Cat Cole" and not reload(cat).server_admin
      assert inbox!(cat) && Repo.get_by(Wx.List, created_by_id: cat.id, title: Wx.SampleList.title())

      token = link |> String.split("/") |> List.last()
      assert {:ok, %{user: %{id: id}, new_user: true, new_account: false}} = Wx.SignIn.finish_link(token)
      assert id == cat.id
      assert {:error, :expired} = Wx.SignIn.finish_link(token)

      # The second time isn't the first.
      {:ok, link} = People.sign_in_link(ann, cat.id)
      assert {:ok, %{new_user: false}} = link |> String.split("/") |> List.last() |> Wx.SignIn.finish_link()

      assert "Added Cat Cole (cat@example.com) to this server" in log(ann)
      assert "Ann added you to this server" in log(cat)
      assert "Ann made a sign-in link for your account" in log(cat)
    end

    test "no name: one is guessed, and they're asked the first time", %{ann: ann} do
      {:ok, %{person: p, link: link}} = People.add(ann, "dora.dean@example.com", " ")
      assert p.name == Wx.SignIn.guess_name("dora.dean@example.com")
      assert {:ok, %{new_account: true}} = link |> String.split("/") |> List.last() |> Wx.SignIn.finish_link()
    end

    test "not an address, one that's here (also as someone's other email), a name that's too long", %{ann: ann, ben: ben} do
      Repo.insert!(%Wx.UserEmail{id: Wx.UUIDv7.generate(), user_id: ben.id, email: "ben@work.example", inserted_at: DateTime.utc_now()})

      for {email, said} <- [{"cat", "doesn't look like"}, {"x@agents.wxnderlist.invalid", "doesn't look like"}, {"BEN@example.com", "already on this server"}, {"ben@work.example", "already on this server"}] do
        assert {:error, {:invalid, message}} = People.add(ann, email, "X")
        assert message =~ said
      end

      assert {:error, {:invalid, "That name is too long" <> _}} = People.add(ann, "cat@example.com", String.duplicate("x", 300))
      refute Wx.Accounts.get_user_by_email("cat@example.com")
    end

    test "an admin can't make the new person an admin in the same breath; the command line can", %{ann: ann} do
      {:ok, %{person: cat}} = People.add(ann, "cat@example.com", "Cat", admin: true)
      refute reload(cat).server_admin
      assert admin!("Dora") |> reload() |> Map.get(:server_admin)
    end
  end

  describe "admins" do
    test "made and unmade, in both logs; doing it twice changes nothing", %{ann: ann, ben: ben} do
      assert :ok = People.set_admin(ann, ben.id, true)
      assert :ok = People.set_admin(ann, ben.id, true)
      assert People.admin?(ben)
      assert Enum.count(log(ben), &(&1 == "Ann made you an admin of this server")) == 1
      assert "Made Ben (ben@example.com) an admin of this server" in log(ann)

      assert :ok = People.set_admin(ben, ann.id, false)
      refute People.admin?(ann)
      assert "Ben made you a member of this server" in log(ann)
    end

    test "the last one can't be made a member, be removed or delete their account, until there's another", %{ann: ann, ben: ben} do
      assert {:error, {:invalid, "This server needs an admin" <> _}} = People.set_admin(ann, ann.id, false)
      assert {:error, {:invalid, _}} = People.set_admin(:command_line, ann.id, false)
      assert {:error, {:invalid, _}} = People.remove(:command_line, ann.id)
      assert {:error, {:invalid, message}} = Wx.AccountDeletion.start(ann)
      assert message =~ "Make someone else an admin first"
      assert {:error, {:invalid, _}} = Wx.Accounts.delete_account(ann)
      assert %{deleted_at: nil, server_admin: true} = reload(ann)
      assert inbox!(ann).deleted_at == nil

      :ok = People.set_admin(ann, ben.id, true)
      {:ok, %{code: code}} = Wx.AccountDeletion.start(ann)
      assert :ok = Wx.AccountDeletion.finish(ann, code)
      assert {:error, {:invalid, _}} = Wx.Accounts.delete_account(ben)
    end

    test "a code for another device: an admin gets one on the web, an app gets a refusal; a member gets one anywhere", %{ann: ann, ben: ben} do
      code = fn user -> Wx.Api.Router.request("POST", "users/#{user.id}/sign_in_code", %{}, user) end
      elsewhere = fn user -> Task.await(Task.async(fn -> code.(user) end)) end
      assert {:ok, %{code: _, link: _}} = code.(ann)
      assert {:error, 422, %{message: "You're an admin of this server." <> _}} = elsewhere.(ann)
      assert {:ok, %{code: _}} = elsewhere.(ben)
      Application.put_env(:wxnderlist, :self_hosted, false)
      assert {:ok, %{code: _}} = elsewhere.(ann)
    end
  end

  test "signing someone out everywhere: their devices, assistants, agents, and links they haven't used", %{ann: ann, ben: ben} do
    {token, _} = sign_in(ben)
    {:ok, %{agent: agent, token: agent_token, mcp_url: url}} = Wx.Agents.create(ben, "Helper")
    {:ok, link} = People.sign_in_link(ann, ben.id)
    {mine, _} = sign_in(ann)
    Repo.insert!(%Wx.MCP.Grant{id: Wx.UUIDv7.generate(), owner_id: ben.id, actor_id: agent.id, client_id: "c", client_name: "Claude", resource: "r", scopes: ["wx:read"], redirect_uri: "u", challenge: "c", created_at: DateTime.utc_now()})

    {:ok, %{url: calendar}} = Wx.McpUrls.rotate_calendar(ben)
    secret = calendar |> Path.basename(".ics")
    assert Wx.McpUrls.user_for_secret(secret, "calendar").id == ben.id

    assert :ok = People.sign_out(ann, ben.id)
    assert Wx.McpUrls.user_for_secret(secret, "calendar") == nil
    assert Wx.Accounts.user_for_token(token) == nil
    assert Wx.Accounts.user_for_token(agent_token) == nil
    assert url |> String.split("/") |> List.last() |> Wx.McpUrls.lookup() == nil
    refute Repo.exists?(Wx.MCP.Grant)
    refute link |> String.split("/") |> List.last() |> Wx.SignIn.link_live?()
    assert Wx.Accounts.user_for_token(mine).id == ann.id
    assert "Ann signed you out everywhere" in log(ben)
    assert {:error, {:invalid, "That's you." <> _}} = People.sign_out(ann, ann.id)
  end

  test "removing: shared lists pass on, their own go, their links stop, and it's in the admin's log", %{ann: ann, ben: ben} do
    cat = person!("Cat")
    shared = list!(ben, "Shared")
    own = list!(ben, "Own")
    share!(ben, shared, cat)
    {:ok, link} = People.sign_in_link(ann, ben.id)

    assert {:error, {:invalid, "That's you." <> _}} = People.remove(ann, ann.id)
    assert :ok = People.remove(ann, ben.id)
    assert reload(ben).deleted_at && reload(own).deleted_at
    assert reload(shared).deleted_at == nil and membership!(cat, shared).role == "owner"
    assert {:error, :expired} = link |> String.split("/") |> List.last() |> Wx.SignIn.finish_link()
    assert "Removed Ben (ben@example.com) from this server" in log(ann)
    assert {:error, :not_found} = People.remove(ann, ben.id)
    # The address is free: they can be added again.
    assert {:ok, _} = People.add(ann, "ben@example.com", "Ben")
  end

  test "the list: by name, found by name or any email, in pages, with devices and files; no agents, no deleted", %{ann: ann, ben: ben} do
    {:ok, _} = Wx.Agents.create(ben, "Helper")
    sign_in(ben)
    list = list!(ben)
    task = task!(ben, list)
    Repo.insert!(%Wx.Attachment{id: Wx.UUIDv7.generate(), task_id: task.id, list_id: list.id, uploader_id: ben.id, name: "a.pdf", content_type: "application/pdf", byte_size: 3_000_000, storage_key: "files/a", state: "ready"})
    Repo.insert!(%Wx.UserEmail{id: Wx.UUIDv7.generate(), user_id: ben.id, email: "brook_b@work.example", inserted_at: DateTime.utc_now()})

    assert {:ok, %{people: [a, b], total: 2, page: 1, pages: 1}} = People.list(ann)
    assert %{name: "Ann", admin: true, devices: 0, last_active: nil, bytes: 0} = a
    assert %{name: "Ben", email: "ben@example.com", admin: false, devices: 1, bytes: 3_000_000, last_active: %DateTime{}} = b
    # Nothing about what's in their lists.
    assert Map.keys(b) |> Enum.sort() == [:admin, :avatar_key, :bytes, :devices, :email, :id, :kind, :last_active, :name]

    for q <- ["be", "BEN@", "brook_b"], do: assert({:ok, %{people: [%{name: "Ben"}]}} = People.list(ann, search: q))
    for q <- ["%", "brookxb", "\\"], do: assert({:ok, %{people: []}} = People.list(ann, search: q))

    for n <- 1..People.page_size(), do: {:ok, _} = Wx.Accounts.create_user(%{"email" => "p#{n}@example.com", "name" => "Person #{n}"}, by: :admin)
    assert {:ok, %{people: first, total: 52, pages: 2}} = People.list(ann)
    assert {:ok, %{people: second, page: 2}} = People.list(ann, page: 9)
    assert length(first) == 50 and length(second) == 2
    assert MapSet.disjoint?(MapSet.new(first, & &1.id), MapSet.new(second, & &1.id))
  end

  describe "the command line" do
    import ExUnit.CaptureIO
    defp run(args), do: with_io(fn -> Wx.Release.people(args) end)

    test "a server with no admin says how to make one, and adding someone who's there as an admin makes them one", %{ann: ann, ben: ben} do
      Repo.update_all(User, set: [server_admin: false])
      assert {:ok, said} = run(["list"])
      assert said =~ "member  ann@example.com  Ann  not signed in" and said =~ "2 people" and said =~ "no admin yet"
      assert {:ok, "\nThis server has no admin yet" <> _} = run(["check"])
      assert {:ok, said} = run(["link", "ben@example.com"])
      assert said =~ "/sign_in/" and said =~ "bin/self-host add <your email> --admin"

      assert {:ok, said} = run(["add", "Ann@example.com", "--admin"])
      assert said =~ "an admin" and said =~ "/sign_in/"
      assert People.admin?(ann) and not People.admin?(ben)
      assert {:ok, ""} = run(["check"])
      assert {:ok, said} = run(["list", "ann"])
      assert said =~ "admin   ann@example.com" and not (said =~ "no admin yet")
    end

    test "add, admin, member, link, remove, and what's refused" do
      assert {:ok, said} = run(["add", "cat@example.com", "--name", "Cat \"C\" Cole; rm -rf"])
      assert said =~ "Added Cat \"C\" Cole; rm -rf (cat@example.com) as a member."
      cat = Wx.Accounts.get_user_by_email("cat@example.com")
      assert {:error, _} = run(["add", "cat@example.com"])
      assert {:ok, _} = run(["admin", "cat@example.com"])
      assert People.admin?(cat)
      assert {:ok, _} = run(["member", "cat@example.com"])
      refute People.admin?(cat)
      assert {:error, said} = run(["member", "ann@example.com"])
      assert said =~ "needs an admin"

      assert {:error, said} = run(["remove", "cat@example.com"])
      assert said =~ "--yes" and reload(cat).deleted_at == nil
      assert {:ok, _} = run(["remove", "cat@example.com", "--yes"])
      assert reload(cat).deleted_at
      assert {:error, said} = run(["link", "cat@example.com"])
      assert said =~ "Nobody on this server has the address cat@example.com."
      for wrong <- [[], ["dance"], ["add"], ["add", "x@example.com", "--root"]], do: assert({:error, _} = run(wrong))
      refute Wx.Accounts.get_user_by_email("x@example.com")

      # What a person sees of it.
      assert "Whoever runs this server added you to this server" in log(Wx.Accounts.get_user_by_email("ben@example.com"))

      # The sign-in-link command is the same one here.
      assert capture_io(fn -> Wx.Release.sign_in_link("nobody@example.com") end) =~ "Nobody on this server"
      Application.put_env(:wxnderlist, :self_hosted, false)
      assert {:error, _} = run(["list"])
      assert capture_io(fn -> Wx.Release.sign_in_link("nobody@example.com") end) =~ "/sign_in/"
    end
  end
end
