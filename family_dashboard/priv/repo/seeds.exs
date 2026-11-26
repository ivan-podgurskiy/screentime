# Explicit only; production startup never seeds synthetic activity automatically.
Family.Households.seed_demo()
IO.puts("Seeded a separate synthetic demo household (slug: demo). No Apple stores were read.")
