defmodule Family.AnalyticsTest do
  use ExUnit.Case, async: true
  alias Family.Analytics

  defp session(device, start, finish, member \\ 1) do
    %{
      device_id: device,
      member_id: member,
      started_at: DateTime.from_iso8601(start) |> elem(1),
      ended_at: DateTime.from_iso8601(finish) |> elem(1)
    }
  end

  test "overlap counts distinct devices per member and unions duplicate app intervals" do
    sessions = [
      session(1, "2026-11-26T10:00:00Z", "2026-11-26T11:00:00Z"),
      session(1, "2026-11-26T10:10:00Z", "2026-11-26T10:20:00Z"),
      session(2, "2026-11-26T10:30:00Z", "2026-11-26T11:30:00Z"),
      session(3, "2026-11-26T10:00:00Z", "2026-11-26T11:00:00Z", 2)
    ]

    assert %{device_seconds: 10800.0, active_seconds: 9000.0, overlap_seconds: 1800.0} =
             Analytics.measure(sessions)
  end

  test "touching intervals never overlap" do
    sessions = [
      session(1, "2026-11-26T10:00:00Z", "2026-11-26T11:00:00Z"),
      session(2, "2026-11-26T11:00:00Z", "2026-11-26T12:00:00Z")
    ]

    assert Analytics.measure(sessions).overlap_seconds == 0
  end

  test "report clips sessions to local calendar dates" do
    sessions = [session(1, "2026-11-25T20:30:00Z", "2026-11-25T21:30:00Z")]
    report = Analytics.summarize(sessions, ~D[2026-11-26], ~D[2026-11-26], "Europe/Istanbul")
    assert report.device_seconds == 1800
    assert Enum.at(report.hourly, 0).seconds == 1800
    assert hd(report.daily).seconds == 1800
  end

  test "fall DST day includes both occurrences of the repeated hour" do
    sessions = [session(1, "2026-11-01T04:00:00Z", "2026-11-02T05:00:00Z")]
    report = Analytics.summarize(sessions, ~D[2026-11-01], ~D[2026-11-01], "America/New_York")
    assert report.device_seconds == 25 * 3600
    assert Enum.at(report.hourly, 1).seconds == 7200
    assert Enum.sum(Enum.map(report.hourly, & &1.seconds)) == report.device_seconds
  end

  test "spring DST day has no invented usage in the skipped hour" do
    sessions = [session(1, "2026-03-08T05:00:00Z", "2026-03-09T04:00:00Z")]
    report = Analytics.summarize(sessions, ~D[2026-03-08], ~D[2026-03-08], "America/New_York")
    assert report.device_seconds == 23 * 3600
    assert Enum.at(report.hourly, 2).seconds == 0
  end

  test "empty history still has complete daily and hourly buckets" do
    report = Analytics.summarize([], ~D[2026-11-20], ~D[2026-11-26], "UTC")
    assert report.active_seconds == 0
    assert length(report.daily) == 7
    assert length(report.hourly) == 24
  end
end
