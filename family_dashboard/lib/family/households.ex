defmodule Family.Households do
  @moduledoc "Explicit household/device provisioning and isolated synthetic demo data."
  alias Family.{Repo, Household, Member, Device, App, UsageSession, Analytics}

  def provision(args) do
    role = Map.get(args, :role, "child")

    with true <-
           Enum.all?([:slug, :member, :platform, :device, :timezone], fn key ->
             value = Map.get(args, key)
             is_binary(value) and byte_size(value) in 1..100 and String.trim(value) != ""
           end),
         true <- Regex.match?(~r/^[a-z][a-z0-9-]{0,63}$/, args.slug),
         true <- args.platform in ["mac", "iphone", "ipad", "unknown"],
         true <- role in ["child", "parent"],
         {:ok, _} <- DateTime.shift_zone(DateTime.utc_now(), args.timezone) do
      Repo.transaction(fn ->
        Repo.insert!(
          %Household{
            slug: args.slug,
            name: "#{String.capitalize(args.slug)} family",
            timezone: args.timezone
          },
          on_conflict: :nothing,
          conflict_target: [:slug]
        )

        family = Repo.get_by!(Household, slug: args.slug)
        if family.demo, do: Repo.rollback(:demo_read_only)
        if family.timezone != args.timezone, do: Repo.rollback(:timezone_mismatch)

        Repo.insert!(%Member{family_id: family.id, name: args.member, role: role},
          on_conflict: :nothing,
          conflict_target: [:family_id, :name]
        )

        member = Repo.get_by!(Member, family_id: family.id, name: args.member)
        if member.role != role, do: Repo.rollback(:role_mismatch)
        token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

        device =
          Repo.insert!(
            %Device{
              member_id: member.id,
              name: args.device,
              platform: args.platform,
              token_hash: :crypto.hash(:sha256, token)
            },
            conflict_target: [:member_id, :name],
            on_conflict: {:replace, [:token_hash, :platform, :updated_at]},
            returning: true
          )

        %{device: device, token: token}
      end)
    else
      _ -> {:error, :invalid_provisioning}
    end
  end

  def seed_demo(
        today \\ DateTime.utc_now()
        |> DateTime.shift_zone!("Europe/Istanbul")
        |> DateTime.to_date()
      ) do
    {:ok, :ok} =
      Repo.transaction(fn ->
        Repo.insert!(
          %Household{
            slug: "demo",
            name: "The Morgan family",
            timezone: "Europe/Istanbul",
            demo: true
          },
          on_conflict: :nothing,
          conflict_target: [:slug]
        )

        family = Repo.get_by!(Household, slug: "demo")
        unless family.demo, do: Repo.rollback(:demo_slug_in_use)

        apps =
          [
            {"com.apple.mobilesafari", "Safari", "Browser"},
            {"com.google.ios.youtube", "YouTube", "Entertainment"},
            {"com.roblox.robloxmobile", "Roblox", "Games"},
            {"com.spotify.client", "Spotify", "Music"},
            {"org.khanacademy.Khan-Academy", "Khan Academy", "Education"},
            {"com.apple.iBooks", "Books", "Reading"},
            {"com.apple.MobileSMS", "Messages", "Communication"}
          ]
          |> Enum.map(fn {bundle, name, category} ->
            Repo.insert!(
              %App{family_id: family.id, bundle_id: bundle, name: name, category: category},
              on_conflict: :nothing,
              conflict_target: [:family_id, :bundle_id]
            )

            Repo.get_by!(App, family_id: family.id, bundle_id: bundle)
          end)

        members = [
          {"Emma", "child", [{"Emma's iPhone", "iphone"}, {"Emma's MacBook", "mac"}]},
          {"Noah", "child", [{"Noah's iPad", "ipad"}, {"Noah's MacBook", "mac"}]},
          {"Alex", "parent", [{"Alex's MacBook", "mac"}]}
        ]

        Enum.with_index(members)
        |> Enum.each(fn {{name, role, devices}, member_index} ->
          Repo.insert!(%Member{family_id: family.id, name: name, role: role},
            on_conflict: :nothing,
            conflict_target: [:family_id, :name]
          )

          member = Repo.get_by!(Member, family_id: family.id, name: name)

          Enum.with_index(devices)
          |> Enum.each(fn {{label, platform}, device_index} ->
            Repo.insert!(%Device{member_id: member.id, name: label, platform: platform},
              on_conflict: :nothing,
              conflict_target: [:member_id, :name]
            )

            device = Repo.get_by!(Device, member_id: member.id, name: label)

            Enum.each(0..29, fn offset ->
              day = Date.add(today, -offset)
              base = Analytics.midnight(day, family.timezone)

              Enum.with_index([7, 13, 17, 20])
              |> Enum.each(fn {hour, slot} ->
                minutes = rem(offset * 7 + member_index * 13 + slot * 11, 20)
                # Both of a child's devices intentionally overlap around 17:00.
                start = DateTime.add(base, hour * 3600 + minutes * 60 + device_index * 300)

                duration =
                  (18 + rem(offset * 17 + member_index * 9 + device_index * 5 + slot * 13, 45)) *
                    60

                app =
                  Enum.at(
                    apps,
                    rem(offset + member_index + device_index * 2 + slot, length(apps))
                  )

                Repo.insert!(
                  %UsageSession{
                    device_id: device.id,
                    application_id: app.id,
                    external_key: "demo:#{day}:#{slot}",
                    started_at: start,
                    ended_at: DateTime.add(start, duration)
                  },
                  conflict_target: [:device_id, :external_key],
                  on_conflict: {:replace, [:started_at, :ended_at, :application_id, :updated_at]}
                )
              end)
            end)
          end)
        end)

        :ok
      end)

    Family.Accounts.bootstrap()
    :ok
  end
end
