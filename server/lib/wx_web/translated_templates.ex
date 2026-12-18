defmodule WxWeb.TranslatedTemplates do
  @moduledoc """
  `~H` that translates the fixed texts of a template, so a template can be written in plain
  English and still show German (or whatever `WxWeb.Gettext` has) without a `gettext(...)` around
  every text. It rewrites the template as it compiles:

  - a text between tags with no `{...}` in it becomes `{gettext("the text")}`, and
  - an attribute `label`, `hint`, `title`, `placeholder`, `aria-label`, `alt`, `data-confirm` or
    `data-copied` given a fixed string becomes `label={gettext("the string")}`.

  A text with something in it (`Remove {@name}?`) or an `&` stays as written: give those a
  `gettext` with bindings. Because the calls are real `gettext` calls once compiled,
  `mix gettext.extract --merge` finds them and `test/wx_web/german_test.exs` fails until each has
  its German.

  Where a module uses it:

      import Phoenix.Component, except: [sigil_H: 2]
      import WxWeb.TranslatedTemplates

  so the lines of the module's own templates stay as they are, and a merge of them stays small.
  """

  @attrs ~w(label hint title placeholder aria-label alt data-confirm data-copied)

  defmacro sigil_H({:<<>>, meta, [template]}, modifiers) when is_binary(template) do
    wrapped = wrap(template)
    quote do: Phoenix.Component.sigil_H(unquote({:<<>>, meta, [wrapped]}), unquote(modifiers))
  end

  @doc "The template with its fixed texts inside `gettext` calls."
  def wrap(template), do: template |> scan([]) |> IO.iodata_to_binary()

  # Text: up to the next tag. Comments and `{...}` are kept whole.
  defp scan("", out), do: Enum.reverse(out)
  defp scan("<%!--" <> _ = rest, out), do: skip_until(rest, "--%>", out)
  defp scan("<!--" <> _ = rest, out), do: skip_until(rest, "-->", out)
  defp scan("<" <> _ = rest, out), do: tag(rest, out)

  defp scan(rest, out) do
    {text, rest} = text_until_tag(rest, [])

    case text_node(text) do
      nil -> scan(rest, [text | out])
      wrapped -> scan(rest, [wrapped | out])
    end
  end

  defp skip_until(rest, closing, out) do
    case :binary.match(rest, closing) do
      {at, len} -> scan(binary_part(rest, at + len, byte_size(rest) - at - len), [binary_part(rest, 0, at + len) | out])
      :nomatch -> Enum.reverse([rest | out])
    end
  end

  defp text_until_tag("", acc), do: {acc |> Enum.reverse() |> IO.iodata_to_binary(), ""}
  defp text_until_tag("<" <> _ = rest, acc), do: {acc |> Enum.reverse() |> IO.iodata_to_binary(), rest}

  defp text_until_tag("{" <> _ = rest, acc) do
    {braced, rest} = balanced(rest)
    text_until_tag(rest, [braced | acc])
  end

  defp text_until_tag(<<c::utf8, rest::binary>>, acc), do: text_until_tag(rest, [<<c::utf8>> | acc])

  # A tag, up to its closing `>`: its attributes are read one by one.
  defp tag("<" <> rest, out), do: attrs(rest, ["<"], out)

  defp attrs("", acc, out), do: Enum.reverse([IO.iodata_to_binary(Enum.reverse(acc)) | out])
  defp attrs(">" <> rest, acc, out), do: scan(rest, [IO.iodata_to_binary(Enum.reverse([">" | acc])) | out])
  defp attrs("/>" <> rest, acc, out), do: scan(rest, [IO.iodata_to_binary(Enum.reverse(["/>" | acc])) | out])

  defp attrs("{" <> _ = rest, acc, out) do
    {braced, rest} = balanced(rest)
    attrs(rest, [braced | acc], out)
  end

  defp attrs(rest, acc, out) do
    case Regex.run(~r/\A((?:#{Enum.join(@attrs, "|")}))="([^"{}]*)"/, rest) do
      [whole, name, value] ->
        attrs(binary_part(rest, byte_size(whole), byte_size(rest) - byte_size(whole)), [attribute(name, value, whole) | acc], out)

      nil ->
        case Regex.run(~r/\A[A-Za-z_:.@-]+="[^"]*"/, rest) || Regex.run(~r/\A[^\s>"{\/]+|\A\s+|\A\//, rest) do
          [whole | _] -> attrs(binary_part(rest, byte_size(whole), byte_size(rest) - byte_size(whole)), [whole | acc], out)
          nil -> attrs(binary_part(rest, 1, byte_size(rest) - 1), [binary_part(rest, 0, 1) | acc], out)
        end
    end
  end

  defp attribute(name, value, whole), do: if(text?(value), do: name <> "=" <> call(value), else: whole)

  # `{...}` as one piece, its own braces counted (strings with braces in them aren't).
  defp balanced(rest), do: balanced(rest, 0, 0, nil)

  defp balanced(rest, at, _depth, _quote) when at >= byte_size(rest), do: {rest, ""}

  defp balanced(rest, at, depth, quote) do
    <<_::binary-size(^at), c, _::binary>> = rest

    cond do
      quote == nil and c == ?{ -> balanced(rest, at + 1, depth + 1, nil)
      quote == nil and c == ?} and depth == 1 -> split(rest, at + 1)
      quote == nil and c == ?} -> balanced(rest, at + 1, depth - 1, nil)
      quote == nil and c == ?" -> balanced(rest, at + 1, depth, ?")
      quote == ?" and c == ?\\ -> balanced(rest, at + 2, depth, quote)
      quote == ?" and c == ?" -> balanced(rest, at + 1, depth, nil)
      true -> balanced(rest, at + 1, depth, quote)
    end
  end

  defp split(rest, at), do: {binary_part(rest, 0, at), binary_part(rest, at, byte_size(rest) - at)}

  # The text node, its spaces kept around the words: nil when it isn't a fixed text.
  defp text_node(text) do
    if text?(text) and not String.contains?(text, ["{", "}", "&", "<%", "%>"]) do
      [_, lead, core, trail] = Regex.run(~r/\A(\s*)(.*?)(\s*)\z/s, text)
      lead <> call(core) <> trail
    end
  end

  defp call(text), do: "{gettext(\"" <> escape(squeeze(text)) <> "\")}"

  defp text?(text), do: Regex.match?(~r/[[:alpha:]]{2}/u, text)
  defp squeeze(text), do: Regex.replace(~r/\s+/, text, " ")
  defp escape(text), do: text |> String.replace("\\", "\\\\") |> String.replace("\"", "\\\"") |> String.replace("\#{", "\\\#{")
end
