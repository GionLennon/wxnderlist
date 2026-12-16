defmodule Wx.LastBackupTest do
  use Wx.DataCase, async: true
  import ExUnit.CaptureIO
  import Wx.SyncHelpers
  alias Wx.LastBackup

  defp said, do: capture_io(fn -> Wx.Release.last_backup() end)

  test "there's only ever the last one, and a restored server has none" do
    assert said() == "none yet\nThere's no backup yet. Make one: bin/self-host backup\n"
    Wx.Release.backup_made(5_000)
    assert said() =~ ", less than 1 MB\n"
    Wx.Release.backup_made(3_000_000_000)
    assert %{bytes: 3_000_000_000, made_at: at} = LastBackup.get()
    assert DateTime.diff(DateTime.utc_now(), at) < 60
    assert Repo.aggregate(LastBackup, :count) == 1
    assert said() =~ ~r/\A\d{4}-\d\d-\d\d \d\d:\d\d UTC, [^\n]+\n\z/
    Wx.Release.backup_forgotten()
    assert LastBackup.get() == nil
  end

  test "with none at all, it's only a worry after the server's first week" do
    Repo.delete_all(LastBackup)
    user!("Ann")
    first = Repo.aggregate(Wx.User, :min, :created_at)
    assert LastBackup.state(nil, DateTime.add(first, 6, :day)) == :new
    assert LastBackup.state(nil, DateTime.add(first, 7, :day)) == :never
  end

  test "it's old after a week" do
    now = ~U[2026-01-10 03:00:00Z]
    assert LastBackup.state(%{made_at: ~U[2026-01-03 03:00:01Z]}, now) == :ok
    assert LastBackup.state(%{made_at: ~U[2026-01-03 03:00:00Z]}, now) == :old

    LastBackup.made(1)
    Repo.update_all(LastBackup, set: [made_at: DateTime.add(DateTime.utc_now(), -8, :day)])
    assert said() =~ "more than a week old"
  end
end
