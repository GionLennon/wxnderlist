defmodule WxWeb.FixtureTexts do
  @moduledoc """
  The words the web shows from the shared fixtures (`fixtures/sign_in_text.json`, `fixtures/empty_states.json`;
  `Wx.SignInText`, `Wx.EmptyState`). They're read by key at run time, so the translations can't find
  them in the code: they're listed here so `mix gettext.extract` does. `WxWeb.TranslationsTest`
  checks the lists match the files.
  """
  use Gettext, backend: WxWeb.Gettext

  def sign_in do
    [
      gettext_noop("To-do lists for you and the people you share them with. Free, and run by volunteers."),
      gettext_noop("Email Me a Code"),
      gettext_noop("Sign In"),
      gettext_noop("Sign in with Apple"),
      gettext_noop("New here? Signing in creates your account.")
    ]
  end

  # The words of a setting's choices (fixtures/settings.json), looked up by key.
  def setting_choices do
    [
      gettext_noop("Always"), gettext_noop("Automatic"), gettext_noop("Never"),
      gettext_noop("Top of list"), gettext_noop("Bottom of list"),
      gettext_noop("Monday"), gettext_noop("Sunday"), gettext_noop("Saturday"),
      gettext_noop("Inbox"), gettext_noop("Overdue and today"), gettext_noop("Off"),
      gettext_noop("Theme default"), gettext_noop("Rounded"), gettext_noop("Grotesk"), gettext_noop("Serif"), gettext_noop("Mono"),
      gettext_noop("System"), gettext_noop("Light"), gettext_noop("Dark")
    ]
  end

  def empty_states do
    [
      gettext_noop("To-dos without a list land here. Type one in the box to add it."),
      gettext_noop("To-dos due today show up here, from all your lists. Add one here and it's due today."),
      gettext_noop("To-dos due tomorrow show up here. Add one here and it's due tomorrow."),
      gettext_noop("Starred to-dos from all your lists show up here. Star one to add it."),
      gettext_noop("To-dos someone assigns to you show up here, from all your lists."),
      gettext_noop("To-dos assigned to agents show up here, by what they're doing. Assign one to an agent to add it."),
      gettext_noop("Every open to-do from all your lists shows up here."),
      gettext_noop("To-dos you complete show up here.")
    ]
  end
end
