defmodule FamilyWeb.ProfilesLive do
  use FamilyWeb, :live_view
  alias Family.{Accounts, Scope}

  def mount(_params, _session, socket) do
    if connected?(socket) and Scope.adult?(socket.assigns.current_scope),
      do:
        Phoenix.PubSub.subscribe(
          Family.PubSub,
          "family:#{socket.assigns.current_scope.family.id}"
        )

    {:ok,
     socket
     |> assign(
       page_title: "Family profiles",
       new_profile: to_form(%{"role" => "child"}, as: :profile)
     )
     |> refresh()}
  end

  def handle_event("create-profile", %{"profile" => params}, socket) do
    case Accounts.create_profile(socket.assigns.current_scope, params) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Profile created. Sign in with its name and personal password.")
         |> assign(:new_profile, to_form(%{"role" => "child"}, as: :profile))
         |> refresh()}

      {:error, :forbidden} ->
        {:noreply, put_flash(socket, :error, "Only adults can create family profiles.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, put_flash(socket, :error, profile_error(changeset))}
    end
  end

  def handle_event("set-password", %{"member_id" => raw_id, "password" => password}, socket)
      when is_binary(raw_id) do
    with {id, ""} <- Integer.parse(raw_id),
         {:ok, _} <- Accounts.set_password(socket.assigns.current_scope, id, password) do
      if id == socket.assigns.current_scope.member.id,
        do: {:noreply, redirect(socket, to: "/login")},
        else:
          {:noreply,
           put_flash(
             socket,
             :info,
             "Personal password updated. Existing sign-ins for this profile have ended."
           )}
    else
      _ ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Cannot update this profile. Passwords need at least 12 characters."
         )}
    end
  end

  def handle_event(_, _, socket),
    do: {:noreply, put_flash(socket, :error, "Invalid profile request.")}

  def handle_info(:profile_updated, socket), do: {:noreply, refresh(socket)}
  def handle_info(:usage_updated, socket), do: {:noreply, socket}

  defp refresh(socket),
    do: stream(socket, :profiles, Scope.members(socket.assigns.current_scope), reset: true)

  defp profile_error(changeset) do
    if Keyword.has_key?(changeset.errors, :name),
      do: "Choose a unique, nonempty profile name (up to 100 characters).",
      else: "Choose Adult or Child and a password of at least 12 characters (up to 1024 bytes)."
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <main class="profiles-page" data-profile-id={@current_scope.member.id}>
        <.link navigate="/" class="back-to-dashboard">Together / Dashboard</.link>
        <div class="page-heading">
          <div>
            <p class="eyebrow">YOUR PRIVATE FAMILY SPACE</p><h1>
              {if Scope.adult?(@current_scope), do: "Family profiles", else: "My profile"}
            </h1><p>
              Signed in as <strong id="current-profile-name">{@current_scope.member.name}</strong>
            </p>
          </div><span class="source-badge">{if Scope.adult?(@current_scope),
            do: "Adult",
            else: "Child"}</span>
        </div>
        <section class="access-explainer">
          <strong>Everyone has their own space.</strong><p>
            Adults see their own activity and children in this family. Children see only their own activity. Another adult's activity stays private.
          </p>
        </section>
        <section class="profile-list" id="profile-list" phx-update="stream">
          <article :for={{dom_id, member} <- @streams.profiles} id={dom_id} class="profile-panel">
            <div id={"profile-card-#{member.id}"} class="profile-summary">
              <span class="member-avatar">{String.first(member.name)}</span><div>
                <h2>{member.name}</h2><p>
                  {if member.role == "parent", do: "Adult", else: "Child"}{if member.id ==
                                                                                @current_scope.member.id,
                                                                              do: " · Your profile",
                                                                              else: ""}
                </p>
              </div>
            </div>
            <.form
              for={to_form(%{})}
              id={"password-form-#{member.id}"}
              method="post"
              phx-submit="set-password"
              phx-value-member_id={member.id}
              class="password-reset-form"
            >
              <label for={"password-#{member.id}"}>{if member.id == @current_scope.member.id,
                do: "Change my password",
                else: "Set or reset personal password"}</label>
              <div>
                <input
                  id={"password-#{member.id}"}
                  type="password"
                  name="password"
                  required
                  minlength="12"
                  autocomplete="new-password"
                  aria-label={"New password for #{member.name}"}
                /><button type="submit" class="primary-button">Save password</button>
              </div>
              <p :if={member.id == @current_scope.member.id}>
                You'll sign in again after changing your password.
              </p>
            </.form>
          </article>
        </section>
        <section :if={Scope.adult?(@current_scope)} class="panel create-profile-panel">
          <h2>Add a family profile</h2><p>Give each person a unique name and a personal password.</p>
          <.form
            for={@new_profile}
            id="new-profile-form"
            method="post"
            phx-submit="create-profile"
            class="new-profile-form"
          >
            <label for="new-profile-name">Profile name<input
              id="new-profile-name"
              name="profile[name]"
              value={@new_profile[:name].value}
              required
              maxlength="100"
              autocomplete="off"
            /></label>
            <label for="new-profile-role">Profile type<select
              id="new-profile-role"
              name="profile[role]"
            ><option value="child">Child</option><option value="parent">Adult</option></select></label>
            <label for="new-profile-password">Personal password<input
              id="new-profile-password"
              name="profile[password]"
              type="password"
              required
              minlength="12"
              autocomplete="new-password"
            /></label>
            <button type="submit" class="primary-button">Create profile</button>
          </.form>
        </section>
        <.form for={to_form(%{})} action="/logout" method="delete" id="profiles-logout">
          <button type="submit" class="text-button">Sign out</button>
        </.form>
      </main>
    </Layouts.app>
    """
  end
end
