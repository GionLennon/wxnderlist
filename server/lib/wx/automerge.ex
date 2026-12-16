defmodule Wx.Automerge do
  @moduledoc """
  Note and page bodies (Automerge documents) on the server, through a small
  Rust NIF (`native/wx_automerge`) around the official automerge crate. Same
  document shapes as the apps and the web: a note is one text object at the
  root key `text`; a page is a map of blocks at the root key `block_map`. Used
  where the server writes them itself (remote MCP, the web's page, copies).
  """

  use Rustler, otp_app: :wxnderlist, crate: "wx_automerge"

  @doc "A new note body holding `text`."
  def new_doc(_text), do: :erlang.nif_error(:nif_not_loaded)

  @doc "The note's text."
  def text(_body), do: :erlang.nif_error(:nif_not_loaded)

  @doc "Replaces the text, recorded as the smallest edits (so it merges with concurrent edits)."
  def set_text(_body, _new), do: :erlang.nif_error(:nif_not_loaded)

  @doc "Both documents' changes in one."
  def merge(_a, _b), do: :erlang.nif_error(:nif_not_loaded)

  # ── Pages (docs/architecture.md, ### page) ──
  # A page's root key `block_map` maps each block's id to a map: `id`, `kind`,
  # `position` (drawn in position order) and `text` (text blocks) or `ref`.
  # Pages saved as a root `blocks` list read too, and become a block map on
  # their first edit. Blocks and ops are maps with string keys, the
  # shapes in fixtures/pages.json; they cross into the NIF as JSON.

  @doc "The page's blocks: `%{\"id\", \"kind\", \"text\"}` or `%{\"id\", \"kind\", \"ref\"}`. No `blocks` (or no body): `[]`."
  def page_blocks(nil), do: []
  def page_blocks(body), do: body |> page_blocks_json() |> Jason.decode!()

  @doc "A new page body holding `blocks`."
  def page_new(blocks), do: page_new_json(Jason.encode!(blocks))

  @doc """
  The page body with `ops` applied in order (fixtures/pages.json, `edits`):
  `set_text` (as the smallest text edits, so it merges), `insert`, `append`,
  `split`, `remove` (joining text blocks it leaves side by side), `move`,
  `set_ref`.
  """
  def page_apply(body, []), do: body
  def page_apply(body, ops), do: page_apply_json(body || "", Jason.encode!(ops))

  @doc false
  def page_blocks_json(_body), do: :erlang.nif_error(:nif_not_loaded)
  @doc false
  def page_new_json(_blocks), do: :erlang.nif_error(:nif_not_loaded)
  @doc false
  def page_apply_json(_body, _ops), do: :erlang.nif_error(:nif_not_loaded)

  @checklist ~r/^\s*[-*] \[( |x|X)\] (.*)$/

  @doc "The projections clients send with a body: plain text and the checklist."
  def projections(text) do
    checklist =
      for line <- String.split(text, "\n"), [_, mark, item] <- [Regex.run(@checklist, line)] do
        %{"text" => item, "checked" => mark != " "}
      end

    %{
      "plain_text" => text,
      "checklist" => checklist,
      "checklist_total" => length(checklist),
      "checklist_done" => Enum.count(checklist, & &1["checked"])
    }
  end

  @doc "Checks or unchecks the nth checklist item (1-based) in `text`."
  def set_checked(text, n, checked) do
    {lines, _} =
      text
      |> String.split("\n")
      |> Enum.map_reduce(0, fn line, seen ->
        if Regex.match?(@checklist, line) do
          seen = seen + 1
          line = if seen == n, do: Regex.replace(~r/\[( |x|X)\]/, line, if(checked, do: "[x]", else: "[ ]"), global: false), else: line
          {line, seen}
        else
          {line, seen}
        end
      end)

    Enum.join(lines, "\n")
  end
end
