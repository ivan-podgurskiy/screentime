defmodule FamilyWeb.Layouts do
  use FamilyWeb, :html
  embed_templates "layouts/*"

  attr :flash, :map, required: true
  attr :current_scope, :any, required: true
  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <div class="profile-layout">
      <div class="flash-notices" aria-live="polite">
        <p :if={Phoenix.Flash.get(@flash, :info)} role="status" class="flash-info">
          {Phoenix.Flash.get(@flash, :info)}
        </p>
        <p :if={Phoenix.Flash.get(@flash, :error)} role="alert" class="flash-error">
          {Phoenix.Flash.get(@flash, :error)}
        </p>
      </div>
      {render_slot(@inner_block)}
    </div>
    """
  end
end
