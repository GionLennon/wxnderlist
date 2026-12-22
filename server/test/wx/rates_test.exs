defmodule Wx.RatesTest do
  # Async: every test counts against its own people, addresses and networks.
  # The numbers come from Wx.Rates.all/0 (config/test.exs raises some).
  use Wx.DataCase, async: true

  import Wx.SyncHelpers
  alias Wx.{Rates, UUIDv7}
  alias Wx.Api.Router

  defp someone, do: UUIDv7.generate()
  defp network, do: {10, :rand.uniform(255), :rand.uniform(255), :rand.uniform(255)}
  defp email, do: "rates-#{UUIDv7.generate()}@example.com"
  defp most(action, scope), do: Rates.all()[action][scope].max
  defp seconds(action, scope), do: Rates.all()[action][scope].seconds

  # Fills a window for an action, as if it had all been done already.
  defp fill(action, [{scope, _}] = who, less \\ 0), do: :ok = Rates.check(action, who, amount: most(action, scope) - less)

  describe "check/3" do
    test "allows under the limit and denies over it, with when to try again" do
      who = [person: someone()]
      for _ <- 1..most(:invitation, :person), do: assert(:ok = Rates.check(:invitation, who))
      assert {:error, {:rate_limited, :invitation, wait}} = Rates.check(:invitation, who)
      assert wait in 1..seconds(:invitation, :person)
    end

    test "a denied try counts nothing" do
      who = [person: someone()]
      fill(:comment, who, 1)
      assert {:error, _} = Rates.check(:comment, who, amount: 2)
      assert :ok = Rates.check(:comment, who)
      assert {:error, _} = Rates.check(:comment, who)
    end

    test "scopes are separate: another person, another network, another action" do
      ann = someone()
      net = network()
      fill(:invitation, person: ann)
      assert {:error, {:rate_limited, :invitation, _}} = Rates.check(:invitation, person: ann, network: net)
      assert :ok = Rates.check(:invitation, person: someone(), network: net)
      assert :ok = Rates.check(:comment, person: ann, network: net)
      # The network wasn't counted when ann was refused: one so far, from the other person.
      fill(:invitation, [network: net], 1)
      assert {:error, _} = Rates.check(:invitation, person: someone(), network: net)
    end

    test "one full scope refuses the whole check" do
      net = network()
      fill(:sign_in_email, network: net)
      assert {:error, {:rate_limited, :sign_in_email, _}} = Rates.check(:sign_in_email, email: email(), network: net)
    end

    test "a new window starts the count again" do
      who = [person: someone()]
      window = seconds(:invitation, :person)
      now = div(System.system_time(:second), window) * window + 10
      :ok = Rates.check(:invitation, who, amount: most(:invitation, :person), now: now)
      assert {:error, {_, _, wait}} = Rates.check(:invitation, who, now: now)
      assert wait == window - 10
      assert {:error, _} = Rates.check(:invitation, who, now: now + wait - 1)
      assert :ok = Rates.check(:invitation, who, now: now + wait)
    end

    test "uploads count bytes" do
      who = [person: someone()]
      half = div(most(:upload_bytes, :person), 2)
      assert :ok = Rates.check(:upload_bytes, who, amount: half)
      assert {:error, {:rate_limited, :upload_bytes, _}} = Rates.check(:upload_bytes, who, amount: half + 2)
      assert :ok = Rates.check(:upload_bytes, who, amount: half)
    end

    test "nothing to count against: allowed" do
      assert :ok = Rates.check(:comment, person: nil, network: nil)
      assert :ok = Rates.check(:not_an_action, person: someone())
    end

    test "when the shared table can't be used, this machine counts with the same limits, and goes back when it can" do
      table = :"wx_rates_gone_#{System.unique_integer([:positive])}"
      who = [person: someone()]
      for _ <- 1..most(:invitation, :person), do: assert(:ok = Rates.check(:invitation, who, table: table))
      assert {:error, {:rate_limited, :invitation, _}} = Rates.check(:invitation, who, table: table)
      assert Rates.fallback?(table) and not Rates.fallback?()
      assert Rates.recheck(table) == :still_down

      Rates.setup(table)
      on_exit(fn -> :mnesia.delete_table(table) end)
      assert Rates.recheck(table) == :ok
      refute Rates.fallback?(table)
      # Back on the shared table, which starts its own count.
      assert :ok = Rates.check(:invitation, who, table: table)
      assert :mnesia.table_info(table, :size) == 1
    end

    test "IP addresses are counted like any other value" do
      assert :ok = Rates.check(:comment, network: {127, 0, 0, 1})
      assert :ok = Rates.check(:comment, network: {0, 0, 0, 0, 0, 0, 0, 1})
    end

    test "the numbers are in fixtures/rates.json" do
      json = Path.expand("../../../fixtures/rates.json", __DIR__) |> File.read!() |> Jason.decode!()
      assert json["invitation"]["person"] == %{"seconds" => 3600, "max" => 50}
      assert json["sign_in_email"]["email"] == %{"seconds" => 600, "max" => 5}
      assert most(:invitation, :person) == 50
    end
  end

  describe "RATE_LIMITS" do
    test "changes only what it names" do
      assert {:ok, %{comment: %{person: %{seconds: 3600, max: 7}}}} == Rates.parse(~s({"comment": {"person": {"max": 7}}}))
      assert {:ok, %{oauth: %{network: %{seconds: 10, max: 5}}}} == Rates.parse(~s({"oauth": {"network": {"seconds": 10, "max": 5}}}))
      assert {:ok, %{}} == Rates.parse("{}")
    end

    test "a mistake is said, and stops the start" do
      for {bad, about} <- [
            {"comment=7", "JSON"},
            {"[1]", "JSON"},
            {~s({"coment": {"person": {"max": 7}}}), "coment"},
            {~s({"comment": {"email": {"max": 7}}}), "email"},
            {~s({"comment": 7}), "comment"},
            {~s({"comment": {"person": 7}}), "whole numbers"},
            {~s({"comment": {"person": {}}}), "whole numbers"},
            {~s({"comment": {"person": {"max": 0}}}), "whole numbers"},
            {~s({"comment": {"person": {"max": "7"}}}), "whole numbers"},
            {~s({"comment": {"person": {"most": 7}}}), "whole numbers"}
          ] do
        assert {:error, message} = Rates.parse(bad)
        assert message =~ about
        assert_raise RuntimeError, message, fn -> Rates.configure(bad) end
      end
    end

    test "unset or blank: the defaults" do
      before = Rates.all()
      assert :ok = Rates.configure(nil)
      assert :ok = Rates.configure(" ")
      assert Rates.all() == before
    end
  end

  test "the sweeper drops windows that have ended" do
    table = :"wx_rates_sweep_#{System.unique_integer([:positive])}"
    Rates.setup(table)
    on_exit(fn -> :mnesia.delete_table(table) end)
    who = [person: someone()]
    window = seconds(:invitation, :person)
    now = div(System.system_time(:second), window) * window

    :ok = Rates.check(:invitation, who, now: now - window, table: table)
    :ok = Rates.check(:invitation, who, now: now, table: table)
    assert :mnesia.table_info(table, :size) == 2

    assert Rates.sweep(now, table) == 1
    assert :mnesia.table_info(table, :size) == 1
    assert Rates.sweep(now + window, table) == 1
    assert :mnesia.table_info(table, :size) == 0
  end

  test "words for when to try again" do
    assert Rates.message(:invitation, 30) == "Too many invitations at once. Try again in a minute."
    assert Rates.message(:comment, 600) == "Too many comments at once. Try again in 10 minutes."
    assert Rates.message(:task, 3600) == "Too many new to-dos at once. Try again in an hour."
    assert Rates.message(:upload_bytes, 30_000) == "Too much uploaded for now. Try again in 9 hours."
    assert %{error: "rate_limited", retry_after: 30, message: _} = Rates.reply(:invitation, 30)
  end

  describe "requests" do
    setup do
      ann = user!("ann")
      list = list!(ann, "Trip")
      {:ok, ann: ann, list: list, task: task!(ann, list, "Pack")}
    end

    test "too many new to-dos: 429 with a message and retry_after, and nothing made", c do
      fill(:task, person: c.ann.id)
      id = UUIDv7.generate()
      assert {:error, 429, %{error: "rate_limited", message: "Too many new to-dos" <> _, retry_after: wait}} =
               Router.request("POST", "tasks", %{"id" => id, "list_id" => c.list.id, "title" => "Socks"}, c.ann)
      assert wait > 0
      refute Repo.get(Wx.Task, id)
      # Edits aren't limited.
      assert {:ok, _} = Router.request("PUT", "tasks/#{c.task.id}", %{"revision" => c.task.revision, "title" => "Pack bags"}, c.ann)
      # Nor what the server writes itself (imports, restoring a backup).
      assert {:ok, _} = Router.call("POST", "tasks", %{"id" => id, "list_id" => c.list.id, "title" => "Socks"}, c.ann)
    end

    test "comments and invitations", c do
      fill(:comment, person: c.ann.id)
      assert {:error, 429, %{message: "Too many comments" <> _}} =
               Router.request("POST", "comments", %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "text" => "hi"}, c.ann)

      fill(:invitation, person: c.ann.id)
      assert {:error, 429, %{message: "Too many invitations" <> _}} =
               Router.request("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => c.list.id, "email" => email()}, c.ann)

      # Adding your own agent invites nobody: not counted, so not refused.
      {:ok, %{agent: agent}} = Wx.Agents.create(c.ann, "Claude", nil)
      assert {:ok, _} =
               Router.request("POST", "list_memberships", %{"id" => UUIDv7.generate(), "list_id" => c.list.id, "agent_id" => agent.id}, c.ann)
    end

    test "invite links: making one, changing its role, and joining by one (a wrong token counts)", c do
      bob = user!("bob")
      fill(:invite_link, person: c.ann.id)
      assert {:error, 429, %{message: "Too many invite links at once" <> _}} =
               Router.request("POST", "invite_links", %{"list_id" => c.list.id, "role" => "editor"}, c.ann)
      assert {:error, 429, _} = Router.request("PUT", "invite_links/#{UUIDv7.generate()}", %{"role" => "viewer"}, c.ann)

      fill(:invite_link_join, person: bob.id)
      assert {:error, 429, %{message: "Too many invite links opened" <> _}} =
               Router.request("POST", "invite_links/join", %{"token" => "guess"}, bob)
    end

    test "invite links in the browser: over the limit, the join page says so", c do
      {:ok, %{link: %{token: token}}} = Router.call("POST", "invite_links", %{"list_id" => c.list.id, "role" => "editor"}, c.ann)
      bob = user!("bob")
      fill(:invite_link_join, person: bob.id)
      conn = Phoenix.ConnTest.build_conn() |> Plug.Test.init_test_session(%{}) |> Plug.Conn.put_session(:token, Wx.Accounts.issue_token(bob, "Web")) |> Phoenix.ConnTest.dispatch(WxWeb.Endpoint, :get, "/join/#{token}")
      assert Phoenix.ConnTest.redirected_to(conn) == "/app"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Too many invite links opened"
      refute Wx.Repo.get_by(Wx.ListMembership, list_id: c.list.id, user_id: bob.id)
    end

    test "the network counts too", c do
      net = network()
      fill(:task, network: net)
      Rates.put_client_ip(net)
      assert {:error, 429, _} = Router.request("POST", "tasks", %{"id" => UUIDv7.generate(), "list_id" => c.list.id, "title" => "A"}, c.ann)
      Rates.put_client_ip(network())
      assert {:ok, _} = Router.request("POST", "tasks", %{"id" => UUIDv7.generate(), "list_id" => c.list.id, "title" => "A"}, c.ann)
    end

    test "uploads count their bytes once per file", c do
      fill(:upload_bytes, [person: c.ann.id], 10)
      file = %{"id" => UUIDv7.generate(), "task_id" => c.task.id, "name" => "a.txt", "content_type" => "text/plain", "byte_size" => 10}
      assert {:ok, _} = Router.request("POST", "files", file, c.ann)
      # Sent again (the upload didn't finish): not counted again.
      assert {:ok, _} = Router.request("POST", "files", file, c.ann)
      assert {:error, 429, %{message: "Too much uploaded" <> _}} =
               Router.request("POST", "files", %{file | "id" => UUIDv7.generate(), "byte_size" => 1}, c.ann)
    end

    test "sign-in emails: per address and per network", c do
      address = email()
      fill(:sign_in_email, email: address)
      assert {:error, {:rate_limited, :sign_in_email, _}} = Wx.SignIn.start(address, ip: network())

      net = network()
      fill(:sign_in_email, network: net)
      assert {:error, {:rate_limited, :sign_in_email, _}} = Wx.SignIn.start(email(), ip: net)
      assert {:ok, _} = Wx.SignIn.start(email(), ip: network())

      # Adding an email to an account sends one too.
      Rates.put_client_ip(net)
      assert {:error, 429, %{message: "Too many sign-in emails" <> _}} = Router.request("POST", "users/#{c.ann.id}/emails", %{"email" => email()}, c.ann)
    end
  end
end
