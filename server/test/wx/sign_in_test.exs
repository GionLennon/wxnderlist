defmodule Wx.SignInTest do
  use Wx.DataCase, async: true

  import Swoosh.TestAssertions
  alias Wx.{Accounts, SignIn}

  test "a code emailed to a new address signs in and creates the account" do
    {:ok, %{code: code}} = SignIn.start("New.Person@Example.com")
    assert_email_sent(fn email ->
      assert email.subject =~ code
      assert [{"", "new.person@example.com"}] = email.to
    end)

    # An older app build names the account at the code step: honoured, and nothing more to ask.
    assert {:ok, %{user: user, token: token, new_user: true, new_account: false}} = SignIn.finish("new.person@example.com", code, name: "Pat", device: "Mac")
    assert user.name == "Pat"
    assert Accounts.user_for_token(token).id == user.id

    # New accounts start with the welcome list (one to-do's page has subtasks, and no note rows); the Inbox stays empty.
    welcome = Wx.Repo.get_by!(Wx.List, created_by_id: user.id, title: Wx.SampleList.title())
    tasks = Wx.Web.tasks(user, {:list, welcome.id})
    assert length(tasks) == 8
    assert hd(tasks).title =~ "Complete a to-do"
    assert Enum.any?(tasks, & &1.starred)
    # The date tip says what happens: the date is set only when the one offered is picked.
    assert Enum.find(tasks, &(&1.title =~ "call mom")).title =~ "then pick the date it offers"
    # Words for every client (no tap, click, swipe or key names), and only #home is a tag.
    titles = Enum.map(tasks, & &1.title)
    for word <- ["tap", "click", "swipe", "⌫"], title <- titles, do: refute(title =~ ~r/\b#{word}\b/iu, title)
    assert [home] = Wx.Web.tags([welcome.id])
    assert home =~ "home"
    # The agents tip says where to set one up, and its page how.
    agents = Enum.find(tasks, &(&1.title =~ "agent"))
    assert agents.title =~ "Settings ▸ Agents"
    assert Wx.Repo.exists?(Ecto.Query.from(p in Wx.Page, where: p.task_id == ^agents.id and like(p.plain_text, "%Add Agent%Setup prompt%")))
    ids = Enum.map(tasks, & &1.id)
    assert Wx.Repo.exists?(Ecto.Query.from(p in Wx.Page, where: p.task_id in ^ids and like(p.plain_text, "Every to-do has a page%[x] Open a to-do\n[ ] Tick this box%")))
    refute Wx.Repo.exists?(Ecto.Query.from(n in Wx.Note, where: n.task_id in ^ids))
    inbox = Wx.Repo.get_by!(Wx.List, created_by_id: user.id, is_inbox: true)
    assert Wx.Web.tasks(user, {:list, inbox.id}) == []

    # Codes work once.
    assert {:error, :expired} = SignIn.finish("new.person@example.com", code)
  end

  test "a new account without a name gets a guess, and says it's new so the app asks once" do
    {:ok, %{code: code}} = SignIn.start("pat.lee@example.com")
    assert {:ok, %{user: user, new_user: true, new_account: true}} = SignIn.finish("pat.lee@example.com", code, device: "Mac")
    assert user.name == "Pat Lee"
    # A blank name (an empty field from an older build) is no name.
    {:ok, %{code: code}} = SignIn.start("sam@example.com")
    assert {:ok, %{user: %{name: "Sam"}, new_account: true}} = SignIn.finish("sam@example.com", code, name: "  ")
    # The emailed link says so too.
    {:ok, %{link: link}} = SignIn.start("kim@example.com")
    assert {:ok, %{user: %{name: "Kim"}, new_user: true, new_account: true}} = SignIn.finish_link(link)
  end

  test "an existing account signs in with its code and gets another device token" do
    {:ok, user} = Accounts.create_user(%{"email" => "ann@example.com", "name" => "Ann"})
    {:ok, %{code: code}} = SignIn.start("ann@example.com")
    assert {:ok, %{user: %{id: id}, new_user: false, new_account: false}} = SignIn.finish("ann@example.com", " #{code} ")
    assert id == user.id
    # A name sent by an older build doesn't rename an existing account.
    {:ok, %{code: code}} = SignIn.start("ann@example.com")
    assert {:ok, %{user: %{name: "Ann"}, new_account: false}} = SignIn.finish("ann@example.com", code, name: "Someone")
    {:ok, %{link: link}} = SignIn.start("ann@example.com")
    assert {:ok, %{new_user: false, new_account: false}} = SignIn.finish_link(link)
  end

  test "wrong codes count down and then burn the request" do
    {:ok, %{code: code}} = SignIn.start("ann@example.com")
    wrong = if code == "000000", do: "111111", else: "000000"
    assert {:error, {:wrong_code, 4}} = SignIn.finish("ann@example.com", wrong)
    for _ <- 1..3, do: SignIn.finish("ann@example.com", wrong)
    assert {:error, {:wrong_code, 0}} = SignIn.finish("ann@example.com", wrong)
    assert {:error, :expired} = SignIn.finish("ann@example.com", code)
  end

  test "the emailed link signs in once" do
    {:ok, %{link: link}} = SignIn.start("ann@example.com")
    assert {:ok, %{user: %{email: "ann@example.com"}}} = SignIn.finish_link(link)
    assert {:error, :expired} = SignIn.finish_link(link)
  end

  test "rate limit and validation" do
    for _ <- 1..5, do: {:ok, _} = SignIn.start("busy@example.com")
    assert {:error, :rate_limited} = SignIn.start("busy@example.com")
    assert {:error, {:invalid, _}} = SignIn.start("not an email")
  end

  test "revoked tokens stop working" do
    {:ok, %{code: code}} = SignIn.start("ann@example.com")
    {:ok, %{token: token}} = SignIn.finish("ann@example.com", code)
    :ok = Accounts.revoke_token(token)
    assert Accounts.user_for_token(token) == nil
  end
end
