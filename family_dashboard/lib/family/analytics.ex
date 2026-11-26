defmodule Family.Analytics do
  @moduledoc "Half-open UTC intervals, clipped into household-local calendar buckets."
  import Ecto.Query
  alias Family.{Repo, Member, Device, App, UsageSession, Scope}

  def report(%Scope{} = scope, filters) do
    family = scope.family
    family_id = family.id
    member_ids = Scope.member_ids(scope)
    first = midnight(filters.from, family.timezone)
    last = midnight(Date.add(filters.to, 1), family.timezone)

    query =
      from s in UsageSession,
        join: d in Device,
        on: s.device_id == d.id,
        join: m in Member,
        on: d.member_id == m.id,
        join: a in App,
        on: s.application_id == a.id,
        where:
          m.family_id == ^family_id and m.id in subquery(member_ids) and a.family_id == ^family_id and
            s.started_at < ^last and s.ended_at > ^first,
        select: %{
          id: s.id,
          started_at: s.started_at,
          ended_at: s.ended_at,
          device_id: d.id,
          device_name: d.name,
          platform: d.platform,
          member_id: m.id,
          member_name: m.name,
          application_id: a.id,
          app_name: a.name,
          category: a.category
        }

    query =
      Enum.reduce([:member_id, :device_id, :application_id], query, fn key, q ->
        case Map.get(filters, key) do
          id when is_integer(id) ->
            case key do
              :member_id -> where(q, [s, d, m, a], m.id == ^id)
              :device_id -> where(q, [s, d, m, a], d.id == ^id)
              :application_id -> where(q, [s, d, m, a], a.id == ^id)
            end

          _ ->
            q
        end
      end)

    # shortcut: load the selected range in memory; move bucketing into SQL before large deployments.
    sessions = Repo.all(query)
    summary = summarize(sessions, filters.from, filters.to, family.timezone)
    clipped = clip(sessions, first, last)

    Map.merge(summary, %{
      members: breakdown(clipped, :member_id, :member_name),
      devices: breakdown(clipped, :device_id, :device_name),
      apps: breakdown(clipped, :application_id, :app_name),
      sessions:
        sessions
        |> Enum.sort_by(&DateTime.to_unix(&1.started_at, :microsecond), :desc)
        |> Enum.take(50),
      session_count: length(sessions)
    })
  end

  def options(%Scope{} = scope) do
    member_ids = Scope.member_ids(scope)

    %{
      members: Scope.members(scope),
      devices:
        Repo.all(from d in Device, where: d.member_id in subquery(member_ids), order_by: d.name),
      apps:
        Repo.all(
          from a in App,
            join: s in UsageSession,
            on: s.application_id == a.id,
            join: d in Device,
            on: s.device_id == d.id,
            where: a.family_id == ^scope.family.id and d.member_id in subquery(member_ids),
            distinct: true,
            order_by: a.name
        )
    }
  end

  def summarize(sessions, from, to, timezone) do
    first = midnight(from, timezone)
    last = midnight(Date.add(to, 1), timezone)
    clipped = clip(sessions, first, last)

    days =
      Enum.map(Date.range(from, to), fn day ->
        %{
          day: day,
          seconds:
            measure(clip(clipped, midnight(day, timezone), midnight(Date.add(day, 1), timezone))).device_seconds
        }
      end)

    hourly = for hour <- 0..23, do: %{hour: hour, seconds: 0.0}

    buckets =
      Enum.flat_map(Date.range(from, Date.add(to, 1)), fn day ->
        Enum.flat_map(0..23, fn hour ->
          time = Time.new!(hour, 0, 0)

          case DateTime.new(day, time, timezone) do
            {:ok, dt} -> [dt]
            {:ambiguous, a, b} -> [a, b]
            {:gap, _, after_gap} -> [after_gap]
          end
        end)
      end)
      |> Enum.sort_by(&DateTime.to_unix(&1, :microsecond))
      |> Enum.uniq_by(&DateTime.to_unix(&1, :microsecond))

    totals =
      buckets
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.reduce(%{}, fn [a, b], acc ->
        if DateTime.compare(a, first) != :lt and DateTime.compare(a, last) == :lt do
          hour = a.hour
          seconds = measure(clip(clipped, a, b)).device_seconds
          Map.update(acc, hour, seconds, &(&1 + seconds))
        else
          acc
        end
      end)

    Map.merge(measure(clipped), %{
      daily: days,
      hourly: Enum.map(hourly, &%{&1 | seconds: Map.get(totals, &1.hour, 0)})
    })
  end

  def measure(sessions) do
    sessions
    |> Enum.group_by(& &1.member_id)
    |> Enum.reduce(%{device_seconds: 0.0, active_seconds: 0.0, overlap_seconds: 0.0}, fn {_member,
                                                                                          rows},
                                                                                         totals ->
      events =
        Enum.flat_map(rows, fn s ->
          [
            {DateTime.to_unix(s.started_at, :microsecond), s.device_id, 1},
            {DateTime.to_unix(s.ended_at, :microsecond), s.device_id, -1}
          ]
        end)
        |> Enum.group_by(&elem(&1, 0))
        |> Enum.sort_by(&elem(&1, 0))

      {result, _, _} =
        Enum.reduce(events, {totals, %{}, nil}, fn {time, changes}, {acc, active, previous} ->
          count = Enum.count(active, fn {_id, n} -> n > 0 end)
          elapsed = if previous, do: (time - previous) / 1_000_000, else: 0

          acc = %{
            device_seconds: acc.device_seconds + elapsed * count,
            active_seconds: acc.active_seconds + if(count > 0, do: elapsed, else: 0),
            overlap_seconds: acc.overlap_seconds + if(count > 1, do: elapsed, else: 0)
          }

          active =
            Enum.reduce(changes, active, fn {_, id, delta}, map ->
              Map.update(map, id, delta, &(&1 + delta))
            end)

          {acc, active, time}
        end)

      result
    end)
  end

  def midnight(day, timezone) do
    dt =
      case DateTime.new(day, ~T[00:00:00], timezone) do
        {:ok, dt} -> dt
        {:ambiguous, first, _} -> first
        {:gap, _, after_gap} -> after_gap
      end

    dt |> DateTime.to_unix(:microsecond) |> DateTime.from_unix!(:microsecond)
  end

  defp clip(sessions, first, last) do
    Enum.flat_map(sessions, fn s ->
      a = if DateTime.compare(s.started_at, first) == :lt, do: first, else: s.started_at
      b = if DateTime.compare(s.ended_at, last) == :gt, do: last, else: s.ended_at
      if DateTime.compare(a, b) == :lt, do: [%{s | started_at: a, ended_at: b}], else: []
    end)
  end

  defp breakdown(sessions, key, label) do
    sessions
    |> Enum.group_by(&Map.fetch!(&1, key))
    |> Enum.map(fn {id, rows} ->
      %{id: id, name: Map.fetch!(hd(rows), label), seconds: measure(rows).device_seconds}
    end)
    |> Enum.sort_by(& &1.seconds, :desc)
  end
end
