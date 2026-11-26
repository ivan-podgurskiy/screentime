defmodule FamilyWeb.DashboardLive do
  use FamilyWeb, :live_view
  alias Family.{Analytics, Scope}

  def mount(_params, _session, socket) do
    family = socket.assigns.current_scope.family

    if family do
      if connected?(socket) do
        topic =
          if Scope.adult?(socket.assigns.current_scope),
            do: "family:#{family.id}",
            else: "member:#{socket.assigns.current_scope.member.id}:usage"

        Phoenix.PubSub.subscribe(Family.PubSub, topic)
      end

      {:ok,
       assign(socket,
         family: family,
         page_title: "Family overview",
         options: Analytics.options(socket.assigns.current_scope)
       )}
    else
      {:ok, assign(socket, family: nil, page_title: "Set up your household")}
    end
  end

  def handle_params(params, _uri, %{assigns: %{family: nil}} = socket),
    do: {:noreply, assign(socket, params: params)}

  def handle_params(params, _uri, socket) do
    today =
      DateTime.utc_now()
      |> DateTime.shift_zone!(socket.assigns.family.timezone)
      |> DateTime.to_date()

    to =
      case Date.from_iso8601(params["to"] || "") do
        {:ok, day} when day.year in 1970..9998 -> day
        _ -> today
      end

    days =
      if params["days"] in ["1", "7", "14", "30"], do: String.to_integer(params["days"]), else: 7

    filters = %{
      from: Date.add(to, 1 - days),
      to: to,
      days: days,
      member_id:
        if(Scope.adult?(socket.assigns.current_scope),
          do: id(params["member_id"]),
          else: socket.assigns.current_scope.member.id
        ),
      device_id: id(params["device_id"]),
      application_id: id(params["application_id"])
    }

    {:noreply,
     socket |> assign(filters: filters, form: to_form(form_values(filters))) |> refresh()}
  end

  def handle_event("filter", params, socket) do
    params = Map.take(params, ["member_id", "device_id", "application_id", "days", "to"])
    {:noreply, push_patch(socket, to: "/?" <> URI.encode_query(params))}
  end

  def handle_event("member", %{"id" => id}, socket) do
    params =
      form_values(socket.assigns.filters) |> Map.merge(%{"member_id" => id, "device_id" => ""})

    {:noreply, push_patch(socket, to: "/?" <> URI.encode_query(params))}
  end

  def handle_info(:profile_updated, socket), do: handle_info(:usage_updated, socket)

  def handle_info(:session_expired, socket), do: {:noreply, redirect(socket, to: "/login")}

  def handle_info(:usage_updated, socket),
    do:
      {:noreply,
       socket |> assign(options: Analytics.options(socket.assigns.current_scope)) |> refresh()}

  defp refresh(socket),
    do:
      assign(
        socket,
        :report,
        Analytics.report(socket.assigns.current_scope, socket.assigns.filters)
      )

  defp form_values(f),
    do:
      Map.new(
        [:member_id, :device_id, :application_id, :days, :to],
        &{to_string(&1), to_string(Map.get(f, &1) || "")}
      )

  defp id(value) when is_binary(value) do
    case Integer.parse(value) do
      {n, ""} when n > 0 and n <= 2_147_483_647 -> n
      _ -> nil
    end
  end

  defp id(_), do: nil

  def duration(seconds) do
    minutes = round(seconds / 60)

    if minutes < 60,
      do: "#{minutes}m",
      else: "#{div(minutes, 60)}h #{String.pad_leading(to_string(rem(minutes, 60)), 2, "0")}m"
  end

  defp height(seconds, rows) do
    maximum = rows |> Enum.map(& &1.seconds) |> Enum.max(fn -> 1 end) |> max(1)
    Float.round(seconds / maximum * 100, 2)
  end

  defp member_seconds(report, member_id),
    do: Enum.find_value(report.members, 0, fn row -> if row.id == member_id, do: row.seconds end)

  defp devices_for(options, member), do: Enum.count(options.devices, &(&1.member_id == member.id))

  defp local_time(dt, tz),
    do: dt |> DateTime.shift_zone!(tz) |> Calendar.strftime("%b %d · %H:%M")

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div :if={!@family} class="login-page">
        <section class="login-card">
          <div class="brand-mark">t</div><h1>Your household starts here.</h1><p>
            No household matches the configured FAMILY_SLUG. Follow the setup guide to create one, or seed the demo.
          </p>
        </section>
      </div>
      <div :if={@family} class="app-shell" data-profile-id={@current_scope.member.id}>
        <aside class="sidebar">
          <a href="/" class="brand"><span class="brand-mark">t</span><span>together<span class="brand-subtitle">FAMILY SCREEN TIME</span></span></a>
          <div class="household-label">
            <span class="household-icon">⌂</span><div>
              {@family.name}<small>Your private space</small>
            </div>
          </div>
          <p class="nav-caption">WORKSPACE</p>
          <nav aria-label="Main navigation">
            <.link navigate="/profiles" class="nav-item" id="profiles-link"><span>♧</span>{if Scope.adult?(
                                                                                                @current_scope
                                                                                              ),
                                                                                              do:
                                                                                                "Manage profiles",
                                                                                              else:
                                                                                                "My profile"}</.link>
            <a href="#overview" class="nav-item selected"><span>◫</span> Overview</a>
            <a href="#family" class="nav-item"><span>♧</span>
            Family members <span class="nav-count">{length(@options.members)}</span></a>
            <a href="#devices" class="nav-item"><span>▣</span>
            Devices <span class="nav-count">{length(@options.devices)}</span></a>
            <a href="#applications" class="nav-item"><span>▦</span> Applications</a>
            <a href="#activity" class="nav-item"><span>◷</span> Activity history</a>
          </nav>
          <div class="sidebar-bottom">
            <div class="privacy-card">
              <span class="privacy-icon">⌑</span><strong>Private by design</strong><p>
                Built for consent.<br />Stored on your hardware.
              </p><span class="local-badge">Local-first architecture</span>
            </div>
            <div class="sidebar-footer">
              <span class="small-avatar">{String.first(@current_scope.member.name)}</span><div>
                <span id="current-profile-name">{@current_scope.member.name}</span><small>{if Scope.adult?(
                                                                                                @current_scope
                                                                                              ),
                                                                                              do:
                                                                                                "Adult profile",
                                                                                              else:
                                                                                                "Child profile"}</small>
              </div><.form for={%{}} action="/logout" method="delete" class="logout-form">
                <button type="submit" class="logout" aria-label="Sign out">↪</button>
              </.form>
            </div>
          </div>
        </aside>
        <div class="main-shell">
          <header class="topbar">
            <div>
              <span class="breadcrumb">Workspace</span><span class="breadcrumb-separator">/</span><strong>Overview</strong>
            </div><div class="topbar-right">
              <span class="private-label">⌑ &nbsp; Private workspace</span><.link
                navigate="/profiles"
                class="small-avatar purple"
                aria-label="My profile"
              >{String.first(@current_scope.member.name)}</.link>
            </div>
          </header>
          <main id="overview" class="dashboard">
            <div class="page-heading">
              <div>
                <p class="eyebrow">A HEALTHIER DIGITAL EVERYDAY</p><h1>
                  {if Scope.adult?(@current_scope), do: "Family overview", else: "My screen time"}<span class="heading-dot">.</span>
                </h1><p>
                  {if Scope.adult?(@current_scope),
                    do: "Your activity and the children in your family.",
                    else: "A private view of your own time online."}
                </p>
              </div><span class={if @family.demo, do: "source-badge demo", else: "source-badge"}>{if @family.demo,
                do: "◇ Synthetic demo",
                else: "⌑ Collector data"}</span>
            </div>
            <div :if={@family.demo} class="demo-notice">
              <span>◇</span><p>
                <strong>A space to explore.</strong>
                You're viewing a fictional household. Mac and iPhone collection have not been validated on this installation.
              </p>
            </div>
            <.form for={@form} id="filters" phx-change="filter" class="filters">
              <label :if={Scope.adult?(@current_scope)}><span>Family member</span><select
                name="member_id"
                aria-label="Family member"
              ><option value="">
                Me and children
              </option><option
                :for={member <- @options.members}
                value={member.id}
                selected={@filters.member_id == member.id}
              >
                {member.name}
              </option></select></label>
              <label><span>Device</span><select name="device_id" aria-label="Device"><option value="">
                All devices
              </option><option
                :for={device <- @options.devices}
                value={device.id}
                selected={@filters.device_id == device.id}
              >
                {device.name}
              </option></select></label>
              <label><span>Application</span><select name="application_id" aria-label="Application"><option value="">
                All applications
              </option><option
                :for={app <- @options.apps}
                value={app.id}
                selected={@filters.application_id == app.id}
              >
                {app.name}
              </option></select></label>
              <label class="period-filter"><span>Period</span><select name="days" aria-label="Period"><option
                :for={n <- [1, 7, 14, 30]}
                value={n}
                selected={@filters.days == n}
              >
                {if n == 1, do: "One day", else: "#{n} days"}
              </option></select></label>
              <label class="date-filter"><span>Ending on</span><input
                type="date"
                name="to"
                value={@filters.to}
                aria-label="Ending on"
              /></label>
            </.form>
            <div class="section-kicker">
              <span>{Calendar.strftime(@filters.from, "%b %d")} – {Calendar.strftime(
                @filters.to,
                "%b %d, %Y"
              )}</span><span>Reported in {@family.timezone}</span>
            </div>
            <section class="metrics" aria-label="Usage totals">
              <article class="metric-card">
                <div><span>Device time</span><span class="metric-icon lilac">▣</span></div><strong id="metric-device">{duration(
                  @report.device_seconds
                )}</strong><p>Combined time across distinct devices</p>
              </article>
              <article class="metric-card">
                <div><span>Active time</span><span class="metric-icon mint">◷</span></div><strong id="metric-active">{duration(
                  @report.active_seconds
                )}</strong><p>Overlaps counted once per person</p>
              </article>
              <article class="metric-card">
                <div><span>Overlapping usage</span><span class="metric-icon peach">▱</span></div><strong id="metric-overlap">{duration(
                  @report.overlap_seconds
                )}</strong><p>Two or more devices, same person</p>
              </article>
              <article class="metric-card accent-card">
                <div><span>Daily average</span><span class="metric-icon">◴</span></div><strong>{duration(
                  @report.device_seconds / @filters.days
                )}</strong><p>Device time per calendar day</p>
              </article>
            </section>
            <section id="family" class="family-section">
              <div class="section-heading">
                <h2>
                  {if Scope.adult?(@current_scope), do: "You and your children", else: "My profile"}
                </h2><button
                  type="button"
                  class="text-button"
                  phx-click="member"
                  phx-value-id=""
                >View everyone</button>
              </div><div class="member-grid">
                <button
                  :for={{member, index} <- Enum.with_index(@options.members)}
                  type="button"
                  class={["member-card", @filters.member_id == member.id && "is-selected"]}
                  phx-click="member"
                  phx-value-id={member.id}
                >
                  <span class={"member-avatar avatar-#{rem(index,4)}"}>{String.first(member.name)}</span><span class="member-details"><strong>{member.name}<span class="role-pill">{if member.role ==
                                                                                                                                                                                         "parent",
                                                                                                                                                                                       do:
                                                                                                                                                                                         "Adult",
                                                                                                                                                                                       else:
                                                                                                                                                                                         "Child"}</span></strong><span>{devices_for(
                    @options,
                    member
                  )} devices · {if @family.demo, do: "Demo activity", else: "Assigned devices"}</span></span><span class="member-total">{duration(
                    member_seconds(@report, member.id)
                  )}<small>device time</small></span>
                </button>
              </div>
            </section>
            <div class="chart-grid">
              <section class="panel trend-panel">
                <div class="panel-heading">
                  <div>
                    <h2>Time, over time</h2><p>Small patterns make the bigger picture.</p>
                  </div><span class="legend"><i></i> Device time</span>
                </div>
                <div
                  class="trend-chart"
                  role="img"
                  aria-label="Daily device time for the selected period"
                >
                  <div class="chart-guide guide-top"></div><div class="chart-guide guide-middle">
                  </div><div class="chart-guide guide-bottom"></div><div class="trend-bars">
                    <div :for={row <- @report.daily} class="trend-column">
                      <div class="bar-track">
                        <div
                          class="trend-bar"
                          style={"height: #{height(row.seconds,@report.daily)}%"}
                          title={"#{row.day}: #{duration(row.seconds)}"}
                        >
                          <span>{duration(row.seconds)}</span>
                        </div>
                      </div><span class="bar-label">{Calendar.strftime(
                        row.day,
                        if(@filters.days <= 7, do: "%a", else: "%d")
                      )}</span>
                    </div>
                  </div>
                </div><div class="chart-footnote">
                  Each day follows your household's local calendar.
                </div>
              </section>
              <section class="panel hourly-panel">
                <div class="panel-heading">
                  <div>
                    <h2>A rhythm to the day</h2><p>When your family's screens are most active.</p>
                  </div><span class="chart-symbol">◷</span>
                </div><div
                  class="hourly-chart"
                  role="img"
                  aria-label="Total device activity by local hour"
                >
                  <div :for={row <- @report.hourly} class="hour-column">
                    <div class="hour-track">
                      <div
                        class="hour-bar"
                        style={"height: #{height(row.seconds,@report.hourly)}%"}
                        title={"#{row.hour}:00 · #{duration(row.seconds)}"}
                      >
                      </div>
                    </div><span class="hour-label">{if rem(row.hour, 6) == 0,
                      do: "#{row.hour}h",
                      else: ""}</span>
                  </div>
                </div><div class="chart-footnote">
                  Totals by local hour. Repeated DST hours are combined.
                </div>
              </section>
            </div>
            <div class="breakdown-grid">
              <section id="applications" class="panel">
                <div class="panel-heading">
                  <div>
                    <h2>Where the time goes</h2><p>Applications in the selected period</p>
                  </div><span class="subtle-badge">{length(@report.apps)} apps</span>
                </div><div :if={@report.apps == []} class="empty-state">
                  No application activity in this view.
                </div><div class="breakdown-list">
                  <div
                    :for={{app, index} <- Enum.with_index(Enum.take(@report.apps, 6))}
                    class="app-row"
                  >
                    <span class={"app-tile app-tile-#{rem(index,4)}"}>{String.first(app.name)}</span><div class="app-detail">
                      <div><strong>{app.name}</strong><span>{duration(app.seconds)}</span></div><div class="progress-track">
                        <span style={"width: #{height(app.seconds,@report.apps)}%"}></span>
                      </div>
                    </div>
                  </div>
                </div>
              </section>
              <section id="devices" class="panel">
                <div class="panel-heading">
                  <div>
                    <h2>Across your devices</h2><p>One family. A few different screens.</p>
                  </div><span class="subtle-badge">{length(@options.devices)} assigned</span>
                </div><div :if={@report.devices == []} class="empty-state">
                  No device activity in this view.
                </div><div class="device-list">
                  <div :for={device <- @report.devices} class="device-row">
                    <span class="device-tile">▣</span><div>
                      <strong>{device.name}</strong><small>{if @family.demo,
                        do: "Synthetic activity",
                        else: "Collector intervals"}</small>
                    </div><strong class="device-duration">{duration(device.seconds)}</strong>
                  </div>
                </div><div class="device-note">
                  A device's owner is assigned explicitly. Ownership isn't inferred from an Apple Account.
                </div>
              </section>
            </div>
            <section id="activity" class="panel activity-panel">
              <div class="panel-heading">
                <div>
                  <h2>The activity behind the numbers</h2><p>
                    Most recent 50 of {@report.session_count} matching sessions · local time
                  </p>
                </div><span class="subtle-badge">{if @family.demo,
                  do: "Demo records",
                  else: "Observed intervals"}</span>
              </div><div class="table-scroll">
                <table>
                  <thead>
                    <tr>
                      <th>Application</th><th>Family member</th><th>Device</th><th>Started</th><th>
                        Full session
                      </th>
                    </tr>
                  </thead><tbody>
                    <tr :for={session <- @report.sessions}>
                      <td><strong>{session.app_name}</strong><small>{session.category}</small></td><td>
                        {session.member_name}
                      </td><td>{session.device_name}</td><td>
                        {local_time(session.started_at, @family.timezone)}
                      </td><td>{duration(DateTime.diff(session.ended_at, session.started_at))}</td>
                    </tr><tr :if={@report.sessions == []}>
                      <td colspan="5" class="empty-state">No sessions match these filters.</td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </section>
            <footer class="dashboard-footer">
              <span><strong>together</strong> &nbsp; A little more awareness. A little more balance.</span><span>Based on
              <a href="https://github.com/nichtlegacy/screentime" target="_blank" rel="noreferrer">nichtlegacy/screentime</a>
              · MIT</span>
            </footer>
          </main>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
