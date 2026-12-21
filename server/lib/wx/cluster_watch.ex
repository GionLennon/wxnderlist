defmodule Wx.ClusterWatch do
  @moduledoc """
  Tells someone when the cluster's machines change: one joined (Fly's proxy
  started a stopped machine because the running ones were past `soft_limit`),
  or one left (stopped again when it wasn't needed, or died). docs/operations.md,
  "More machines when it's busy".

  Off unless `ALERT_USER_ID` names an account (`config :wxnderlist, Wx.ClusterWatch,
  to: user_id`): that person gets a push on their devices and an email.

  Every machine watches (`:net_kernel.monitor_nodes/1`) and waits until nothing
  has changed for a while (`settle_ms`, 2 minutes) before comparing the number
  of machines with the last one it saw settle. Only the machine that has been up
  longest speaks, so one change is one message. After a deploy (or a restart),
  the first settle says "deployed", with the commit and how many machines there
  are (it doesn't know what came before). Nothing is said while machines of different releases are in the
  cluster (a deploy replaces them one by one; node names carry the release:
  `<app>-<image>@<ip>`).
  """
  use GenServer
  require Logger

  @settle_ms 120_000

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def child_spec(opts), do: %{id: __MODULE__, start: {__MODULE__, :start_link, [opts]}}

  @doc "When this machine started, in wall-clock milliseconds (the oldest one speaks)."
  def booted_at, do: System.os_time(:millisecond) - elem(:erlang.statistics(:wall_clock), 0)

  # MARK: Deciding (plain functions, tested without a cluster)

  @doc """
  One settle: `{reported, message | nil}`. `reported` is the count last seen
  settled (nil before the first), `nodes` everyone now (this one included),
  `speaker?` whether this machine is the one that speaks.
  """
  def settle(reported, nodes, speaker?) do
    count = length(nodes)

    cond do
      not same_release?(nodes) -> {count, nil}
      count == reported -> {count, nil}
      not speaker? -> {count, nil}
      true -> {count, {reported, count}}
    end
  end

  @doc "Whether every node runs the same release: the part of its name before `@`."
  def same_release?(nodes), do: nodes |> Enum.map(&release/1) |> Enum.uniq() |> length() <= 1

  defp release(node), do: node |> Atom.to_string() |> String.split("@") |> hd()

  @doc "The node that has been up longest (ties: the smaller name), from `[{node, booted_at}]`."
  def speaker([]), do: nil
  def speaker(booted), do: booted |> Enum.min_by(fn {node, at} -> {at, Atom.to_string(node)} end) |> elem(0)

  @doc """
  What the message says: which server (first, so it's read even where a title is cut short),
  how many machines now and before, and each one's sockets. With no count before (`was` nil):
  deployed, with the commit (`Wx.Build.commit/0`, nil on a local server).
  """
  def message(server, was, now, sockets, commit \\ nil) do
    per = sockets |> Enum.map(&format/1) |> Enum.join(" · ")
    machines = if now == 1, do: "1 machine", else: "#{now} machines"

    if was do
      {"#{server}: #{machines} now (was #{was})", "Sockets on each: #{per}."}
    else
      {"#{server}: deployed" <> if(commit, do: " #{commit}", else: ""), "#{machines}. Sockets on each: #{per}."}
    end
  end

  @doc "A server's short name, from its host: `wx-staging` for `wx-staging.fly.dev`, else the host."
  def server_name(host), do: String.replace_suffix(host, ".fly.dev", "")

  defp format(n) when is_integer(n), do: n |> Integer.to_string() |> String.replace(~r/\B(?=(\d{3})+$)/, ",")
  defp format(_), do: "?"

  # MARK: The process

  @impl true
  def init(opts) do
    config = Keyword.merge(Application.get_env(:wxnderlist, __MODULE__, []), opts)

    case config[:to] do
      to when is_binary(to) and to != "" ->
        :ok = :net_kernel.monitor_nodes(true)
        state = %{to: to, reported: nil, timer: nil, settle_ms: config[:settle_ms] || @settle_ms}
        {:ok, schedule(state)}

      _ ->
        :ignore
    end
  end

  @impl true
  def handle_info({change, _node}, state) when change in [:nodeup, :nodedown], do: {:noreply, schedule(state)}

  def handle_info(:settle, state) do
    nodes = [node() | Node.list()]
    speaker? = speaker(booted(nodes)) == node()
    {reported, said} = settle(state.reported, nodes, speaker?)

    with {was, now} <- said do
      {title, body} = message(server_name(WxWeb.Endpoint.host()), was, now, sockets(nodes), Wx.Build.commit())
      tell(state.to, title, body)
    end

    {:noreply, %{state | reported: reported, timer: nil}}
  end

  def handle_info(_, state), do: {:noreply, state}

  defp schedule(%{timer: timer} = state) do
    if timer, do: Process.cancel_timer(timer)
    %{state | timer: Process.send_after(self(), :settle, state.settle_ms)}
  end

  defp booted(nodes) do
    nodes
    |> :erpc.multicall(__MODULE__, :booted_at, [], 5_000)
    |> Enum.zip(nodes)
    |> Enum.flat_map(fn
      {{:ok, at}, node} -> [{node, at}]
      _ -> []
    end)
  end

  defp sockets(nodes) do
    nodes
    |> :erpc.multicall(Wx.Status, :sockets, [], 5_000)
    |> Enum.map(fn
      {:ok, n} -> n
      _ -> nil
    end)
  end

  defp tell(user_id, title, body) do
    case Wx.Repo.get(Wx.User, user_id) do
      %Wx.User{deleted_at: nil} = user ->
        note = %{kind: "machines", user_id: user.id, title: title, body: body, task_id: nil, list_id: nil, thread: "machines", collapse: "machines"}
        Wx.Push.send_now(user.id, note)

        if user.email do
          Swoosh.Email.new()
          |> Swoosh.Email.to(user.email)
          |> Swoosh.Email.from(Application.get_env(:wxnderlist, :mail_from))
          |> Swoosh.Email.subject(title)
          |> Swoosh.Email.text_body(body <> "\n")
          |> Wx.Mailer.send("alert")
        end

      _ ->
        Logger.warning("Wx.ClusterWatch: ALERT_USER_ID doesn't name an account")
    end
  rescue
    e -> Logger.warning("Wx.ClusterWatch: couldn't tell: #{Exception.message(e)}")
  end
end
