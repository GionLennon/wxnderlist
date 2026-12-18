defmodule WxWeb.TranslatedTemplatesTest do
  use ExUnit.Case, async: true
  alias WxWeb.TranslatedTemplates, as: T

  test "a fixed text between tags goes through gettext, its spaces stay" do
    assert T.wrap(~S|<p class="x">  Nothing yet.
 </p>|) == ~S|<p class="x">  {gettext("Nothing yet.")}
 </p>|
  end

  test "a text with something in it, an entity or no words stays as written" do
    for t <- ["<p>Remove {@name}?</p>", "<p>Fish &amp; chips</p>", "<p> · </p>", "<p>{@x}</p>"], do: assert(T.wrap(t) == t)
  end

  test "the listed attributes with a fixed string, and no others" do
    assert T.wrap(~S|<.setting label="Week starts on" id="x" hint="A bit" />|) ==
             ~S|<.setting label={gettext("Week starts on")} id="x" hint={gettext("A bit")} />|

    t = ~S|<input name="email" value="ann" class="wx-grow" />|
    assert T.wrap(t) == t
  end

  test "braces with strings and a > inside don't end a tag or a text" do
    assert T.wrap(~S|<button :if={a > 1} phx-click={JS.dispatch("x>y", to: "#a")} title={@t}>Copy Link</button>|) ==
             ~S|<button :if={a > 1} phx-click={JS.dispatch("x>y", to: "#a")} title={@t}>{gettext("Copy Link")}</button>|
  end

  test "comments are kept, quotes in a text are escaped" do
    assert T.wrap(~S|<%!-- Says "hi" --%><p>It said "hi".</p>|) == ~S|<%!-- Says "hi" --%><p>{gettext("It said \"hi\".")}</p>|
  end
end
