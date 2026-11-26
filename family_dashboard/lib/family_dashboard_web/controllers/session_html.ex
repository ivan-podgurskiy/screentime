defmodule FamilyWeb.SessionHTML do
  use FamilyWeb, :html

  def login(assigns) do
    ~H"""
    <main class="login-page">
      <section class="login-card">
        <div class="brand-mark">t</div>
        <p class="eyebrow">TOGETHER / FAMILY SCREEN TIME</p>
        <h1>A little insight.<br />A better balance.</h1>
        <p>Sign in to your personal family profile.</p>
        <.form for={@form} id="login-form" method="post" action="/login" class="login-form">
          <label for="profile-name">Profile name</label>
          <input
            id="profile-name"
            name="name"
            value={@form[:name].value}
            autocomplete="username"
            required
            maxlength="100"
          />
          <label for="password">Personal password</label>
          <input
            id="password"
            name="password"
            type="password"
            autocomplete="current-password"
            required
            minlength="12"
          />
          <p :if={@error} role="alert" class="error">{@error}</p>
          <button class="primary-button" type="submit">Open my dashboard</button>
        </.form>
        <p class="login-note">Adults see themselves and children. Children see only themselves.</p>
      </section>
    </main>
    """
  end
end
