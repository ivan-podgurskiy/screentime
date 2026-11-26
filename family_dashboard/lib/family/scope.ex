defmodule Family.Scope do
  @moduledoc "The signed-in member's query boundary: self, plus children for adults."
  import Ecto.Query
  alias Family.{Member, Repo}
  defstruct [:member, :family]

  def for_member(%Member{} = member) do
    member = Repo.preload(member, :family)
    %__MODULE__{member: member, family: member.family}
  end

  def adult?(%__MODULE__{member: %{role: "parent"}}), do: true
  def adult?(_), do: false

  def members_query(%__MODULE__{member: member} = scope) do
    query = from m in Member, where: m.family_id == ^member.family_id

    if adult?(scope),
      do: where(query, [m], m.id == ^member.id or m.role == "child"),
      else: where(query, [m], m.id == ^member.id)
  end

  def member_ids(scope), do: from(m in members_query(scope), select: m.id)
  def members(scope), do: Repo.all(from m in members_query(scope), order_by: m.name)
end
