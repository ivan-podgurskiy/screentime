defmodule Family.Accounts do
  @moduledoc "Personal credentials, revocable browser sessions and profile permissions."
  import Ecto.Query
  import Ecto.Changeset
  alias Family.{Repo, Member, Household, Scope, LoginSession}
  @iterations 600_000

  def hash_password(password) do
    salt = :crypto.strong_rand_bytes(16)
    salt <> :crypto.pbkdf2_hmac(:sha256, password, salt, @iterations, 32)
  end

  def authenticate(slug, name, password) when is_binary(name) and is_binary(password) do
    member =
      if byte_size(name) <= 400 do
        Repo.one(
          from m in Member,
            join: f in Household,
            on: m.family_id == f.id,
            where: f.slug == ^slug and m.name == ^String.trim(name),
            preload: [:family]
        )
      end

    hash = if member, do: member.password_hash
    if verify_password(password, hash), do: member, else: nil
  end

  def authenticate(_, _, _), do: nil

  defp verify_password(password, hash) do
    {salt, expected, valid?} =
      case hash do
        <<salt::binary-size(16), digest::binary-size(32)>> -> {salt, digest, true}
        _ -> {<<0::128>>, <<0::256>>, false}
      end

    candidate = if byte_size(password) <= 1024, do: password, else: ""
    digest = :crypto.pbkdf2_hmac(:sha256, candidate, salt, @iterations, 32)
    Plug.Crypto.secure_compare(digest, expected) and valid?
  end

  def start_session(%Member{} = member, previous \\ nil) do
    Repo.transaction(fn ->
      current =
        Repo.one(
          from m in Member,
            where:
              m.id == ^member.id and m.auth_version == ^member.auth_version and
                not is_nil(m.password_hash),
            lock: "FOR UPDATE"
        )

      unless current, do: Repo.rollback(:invalid_session)
      end_session(previous)
      now = DateTime.utc_now()
      Repo.delete_all(from s in LoginSession, where: s.expires_at <= ^now)
      token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

      expires =
        DateTime.add(
          now,
          Application.get_env(:family_dashboard, :session_max_age_seconds, 43_200)
        )

      Repo.insert!(%LoginSession{
        token_hash: :crypto.hash(:sha256, token),
        member_id: current.id,
        expires_at: expires
      })

      token
    end)
  end

  def end_session(token) when is_binary(token) and byte_size(token) in 32..128,
    do:
      Repo.delete_all(
        from s in LoginSession, where: s.token_hash == ^:crypto.hash(:sha256, token)
      )

  def end_session(_), do: {0, nil}

  def session_active?(token) do
    now = DateTime.utc_now()

    Repo.exists?(
      from s in LoginSession,
        where: s.token_hash == ^:crypto.hash(:sha256, token) and s.expires_at > ^now
    )
  end

  def create_profile(%Scope{} = scope, params) when is_map(params) do
    result =
      Repo.transaction(fn ->
        current = lock_scope!(scope)
        unless Scope.adult?(current), do: Repo.rollback(:forbidden)

        changeset =
          %Member{family_id: current.family.id}
          |> cast(params, [:name, :role])
          |> update_change(:name, &String.trim/1)
          |> validate_required([:name, :role])
          |> validate_length(:name, min: 1, max: 100)
          |> validate_inclusion(:role, ["child", "parent"])
          |> unique_constraint(:name, name: :members_family_id_name_index)
          |> password_changeset(params["password"])

        case Repo.insert(changeset) do
          {:ok, member} -> member
          {:error, changeset} -> Repo.rollback(changeset)
        end
      end)

    if match?({:ok, _}, result),
      do: Phoenix.PubSub.broadcast(Family.PubSub, "family:#{scope.family.id}", :profile_updated)

    result
  end

  def create_profile(_, _), do: {:error, :forbidden}

  def set_password(%Scope{} = scope, member_id, password)
      when is_integer(member_id) and member_id > 0 and member_id <= 2_147_483_647 do
    result =
      Repo.transaction(fn ->
        current = lock_scope!(scope)

        member =
          Repo.one(
            from m in Scope.members_query(current), where: m.id == ^member_id, lock: "FOR UPDATE"
          )

        unless member, do: Repo.rollback(:forbidden)
        unless valid_password?(password), do: Repo.rollback(:invalid_password)
        write_password(member, password)
      end)

    notify_password_change(result)
    result
  end

  def set_password(_, _, _), do: {:error, :forbidden}

  defp lock_scope!(scope) do
    Repo.one!(from f in Household, where: f.id == ^scope.family.id, lock: "FOR UPDATE")

    member =
      Repo.one(
        from m in Member,
          where:
            m.id == ^scope.member.id and m.family_id == ^scope.family.id and
              m.auth_version == ^scope.member.auth_version,
          lock: "FOR UPDATE"
      )

    unless member, do: Repo.rollback(:forbidden)
    Scope.for_member(member)
  end

  defp write_password(member, password) do
    updated =
      member
      |> change(password_hash: hash_password(password), auth_version: member.auth_version + 1)
      |> Repo.update!()

    Repo.delete_all(from s in LoginSession, where: s.member_id == ^member.id)
    updated
  end

  defp notify_password_change({:ok, member}),
    do: Phoenix.PubSub.broadcast(Family.PubSub, "member:#{member.id}", :profile_updated)

  defp notify_password_change(_), do: :ok

  defp password_changeset(changeset, password) do
    if valid_password?(password),
      do: put_change(changeset, :password_hash, hash_password(password)),
      else:
        add_error(
          changeset,
          :password,
          "must contain at least 12 characters and at most 1024 bytes"
        )
  end

  defp valid_password?(password),
    do: is_binary(password) and byte_size(password) <= 1024 and String.length(password) >= 12

  @doc "Operator-only enrollment/recovery; deliberately has no HTTP route."
  def enroll_profile(slug, name, role, password) do
    if is_binary(name) and String.length(String.trim(name)) in 1..100 and
         role in ["parent", "child"] and valid_password?(password) do
      result =
        Repo.transaction(fn ->
          family = Repo.one(from f in Household, where: f.slug == ^slug, lock: "FOR UPDATE")
          unless family, do: Repo.rollback(:family_missing)

          member =
            Repo.get_by(Member, family_id: family.id, name: String.trim(name)) ||
              Repo.insert!(%Member{family_id: family.id, name: String.trim(name), role: role})

          if member.role != role, do: Repo.rollback(:role_mismatch)
          updated = write_password(member, password)

          family
          |> change(profiles_initialized_at: family.profiles_initialized_at || DateTime.utc_now())
          |> Repo.update!()

          updated
        end)

      notify_password_change(result)
      result
    else
      {:error, :invalid_profile}
    end
  end

  def bootstrap do
    bootstrap(
      Application.fetch_env!(:family_dashboard, :family_slug),
      Application.get_env(:family_dashboard, :profile_bootstrap_password)
    )
  end

  def bootstrap(slug, password) do
    if valid_password?(password) do
      {:ok, :ok} =
        Repo.transaction(fn ->
          family = Repo.one(from f in Household, where: f.slug == ^slug, lock: "FOR UPDATE")

          if family && is_nil(family.profiles_initialized_at) do
            active? =
              Repo.exists?(
                from m in Member, where: m.family_id == ^family.id and not is_nil(m.password_hash)
              )

            adult =
              Repo.one(
                from m in Member,
                  where: m.family_id == ^family.id and m.role == "parent",
                  order_by: m.id,
                  limit: 1
              )

            if active? or adult do
              unless active?, do: write_password(adult, password)
              family |> change(profiles_initialized_at: DateTime.utc_now()) |> Repo.update!()
            end
          end

          :ok
        end)
    end

    :ok
  end
end
