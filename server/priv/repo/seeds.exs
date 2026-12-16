# Development seeds: two users sharing a list, plus a private list each.
#
#     mix run priv/repo/seeds.exs
#
# Prints a development token for each user.

alias Wx.{Accounts, Lists, Memberships, Tasks, UUIDv7}

{:ok, ann, ann_token} = Accounts.dev_sign_in("ann@example.com", "Ann")
{:ok, bob, bob_token} = Accounts.dev_sign_in("bob@example.com", "Bob")

{:ok, %{value: groceries}} = Lists.create(ann, %{"id" => UUIDv7.generate(), "title" => "Groceries"})
{:ok, _} = Lists.create(ann, %{"id" => UUIDv7.generate(), "title" => "Reading"})
{:ok, _} = Lists.create(bob, %{"id" => UUIDv7.generate(), "title" => "Gift ideas"})

{:ok, %{value: invite}} =
  Memberships.invite(ann, %{"id" => UUIDv7.generate(), "list_id" => groceries.id, "email" => bob.email})

{:ok, _} = Memberships.update(bob, invite.id, %{"revision" => invite.revision, "status" => "accepted"})

for title <- ["Oat milk", "Sourdough", "Olive oil", "Coffee beans", "Lemons"] do
  {:ok, _} = Tasks.create(ann, %{"id" => UUIDv7.generate(), "list_id" => groceries.id, "title" => title})
end

IO.puts("ann@example.com token: #{ann_token}")
IO.puts("bob@example.com token: #{bob_token}")
