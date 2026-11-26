defmodule FamilyWeb.SessionHTML do
  use FamilyWeb, :html

  def login(assigns) do
    ~H"""
    <main class="login-page">
      <section class="login-card">
        <div class="brand-mark">t</div>
        <p class="eyebrow">TOGETHER / FAMILY SCREEN TIME</p>
        <h1>A little insight.<br />A better balance.</h1>
        <p>Your family's digital day, in one private place.</p>
        <form method="post" action="/login" class="login-form">
          <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
          <label for="password">Household password</label>
          <input
            id="password"
            name="password"
            type="password"
            autocomplete="current-password"
            required
            minlength="12"
          />
          <p :if={@error} role="alert" class="error">{@error}</p>
          <button class="primary-button" type="submit">Open family dashboard</button>
        </form>
        <p class="login-note">Local-first. Your data stays on your hardware.</p>
      </section>
    </main>
    """
  end
end
