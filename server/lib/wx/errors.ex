defmodule Wx.Errors do
  @moduledoc """
  The server's recent errors, in memory, so production can say what went wrong
  without anyone reading its log (`GET /_status`, `bin/production-status`).

  One row per kind of error: its first line (at most 200 characters), where in our
  code it happened (up to 6 `lib/wx…` frames), how many times, when first and last,
  and the last few references. Never request params or anything people wrote: only
  the first line of a message and file names with line numbers. At most 200 kinds;
  the least recently seen goes first. Per machine, and a restart starts it empty.

  Two ways in: `record/4`, from code that rescues an exception (a socket request's
  500, whose reply carries the reference), and a logger handler for everything that
  logs an error (a crashed LiveView, an Oban job, an HTTP request).
  """
  use GenServer

  @table :wx_errors
  @most 200

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, write_concurrency: true])
    :logger.add_handler(:wx_errors, Wx.Errors.Handler, %{level: :error})
    {:ok, nil}
  end

  @impl true
  def terminate(_reason, _state), do: :logger.remove_handler(:wx_errors)

  @doc "Records an exception; returns its reference (for the 500's reply)."
  def record(kind, reason, stacktrace, where \\ nil) do
    text = Exception.format(kind, reason, stacktrace)
    note(first_line(text), frames(text), where)
  end

  @doc "Records a logged error (the handler)."
  def note_log(text) when is_binary(text), do: note(first_line(text), frames(text), nil)

  defp note(line, frames, where) do
    ref = :crypto.strong_rand_bytes(5) |> Base.encode32(case: :lower, padding: false)

    if :ets.whereis(@table) != :undefined do
      key = signature(line)
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      case :ets.lookup(@table, key) do
        [{^key, row}] ->
          :ets.insert(@table, {key, %{row | count: row.count + 1, last_at: now, refs: Enum.take([ref | row.refs], 5)}})

        [] ->
          :ets.insert(@table, {key, %{message: line, frames: frames, where: where, count: 1, first_at: now, last_at: now, refs: [ref]}})
          trim()
      end

      :telemetry.execute([:wx, :errors], %{count: 1}, %{})
    end

    ref
  end

  @doc "Kinds of error, most recently seen first; with `since`, only those seen since then."
  def recent(since \\ nil) do
    if :ets.whereis(@table) == :undefined do
      []
    else
      @table
      |> :ets.tab2list()
      |> Enum.map(&elem(&1, 1))
      |> Enum.filter(&(is_nil(since) or DateTime.compare(&1.last_at, since) != :lt))
      |> Enum.sort_by(& &1.last_at, {:desc, DateTime})
    end
  end

  def clear, do: if(:ets.whereis(@table) != :undefined, do: :ets.delete_all_objects(@table), else: :ok)

  defp trim do
    if :ets.info(@table, :size) > @most do
      {key, _} = @table |> :ets.tab2list() |> Enum.min_by(fn {_, row} -> row.last_at end, DateTime)
      :ets.delete(@table, key)
    end
  end

  # The first line that says something (Exception.format starts with "** (Kind) message").
  defp first_line(text) do
    text
    |> String.split("\n", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.find("", &(&1 != ""))
    |> String.slice(0, 200)
  end

  # Where in our code: "lib/wx/sync/tree.ex:120" and the like, in order, without repeats.
  defp frames(text) do
    ~r{lib/wx[\w/]*\.ex:\d+}
    |> Regex.scan(text)
    |> List.flatten()
    |> Enum.uniq()
    |> Enum.take(6)
  end

  # The same kind of error with different ids or numbers is one row.
  defp signature(line) do
    line
    |> String.replace(~r/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/, "<id>")
    |> String.replace(~r/\d+/, "<n>")
  end
end

defmodule Wx.Errors.Handler do
  @moduledoc false
  # An Erlang logger handler: every error-level event, as text, to Wx.Errors.
  # Errors recorded already (metadata wx_recorded: true) aren't counted twice.

  def log(%{meta: %{wx_recorded: true}}, _config), do: :ok

  def log(%{msg: msg}, _config) do
    Wx.Errors.note_log(text(msg))
  rescue
    _ -> :ok
  end

  defp text({:string, s}), do: IO.chardata_to_string(s)
  # A report can hold a process's state (people's data): only an exception found in it, or its label.
  defp text({:report, report}) do
    case exception_in(report, 6) do
      {e, stack} -> Exception.format(:error, e, stack)
      nil -> "a report: " <> label(report)
    end
  end
  defp text({format, args}) when is_list(args), do: format |> :io_lib.format(args) |> IO.chardata_to_string()
  defp text(_other), do: "an error event"

  defp exception_in({e, stack}, _depth) when is_exception(e) and is_list(stack), do: {e, stack}
  defp exception_in(e, _depth) when is_exception(e), do: {e, []}
  defp exception_in(_term, 0), do: nil
  defp exception_in(term, depth) when is_map(term), do: term |> Map.values() |> Enum.find_value(&exception_in(&1, depth - 1))
  defp exception_in(term, depth) when is_list(term), do: term |> Enum.take(20) |> Enum.find_value(&exception_in(&1, depth - 1))
  defp exception_in(term, depth) when is_tuple(term), do: term |> Tuple.to_list() |> Enum.find_value(&exception_in(&1, depth - 1))
  defp exception_in(_term, _depth), do: nil

  defp label(report) when is_map(report), do: inspect(Map.get(report, :label, Map.keys(report) |> Enum.take(5)), limit: 10)
  defp label(report) when is_list(report), do: inspect(Keyword.get(report, :label, :unknown), limit: 10)
  defp label(_), do: "unknown"
end
