defmodule FamilyWeb.IngestionController do
  use FamilyWeb, :controller
  alias Family.Ingestion

  def create(conn, params) do
    device =
      case get_req_header(conn, "authorization") do
        ["Bearer " <> token] -> Ingestion.authenticate(token)
        _ -> nil
      end

    if device do
      case Ingestion.ingest(device, params) do
        {:ok, count} ->
          json(conn, %{accepted: count})

        {:error, _} ->
          conn
          |> put_status(422)
          |> json(%{
            error:
              "Invalid batch. Supply 1–1000 sessions with bounded strings and positive explicit-offset intervals."
          })
      end
    else
      conn |> put_status(401) |> json(%{error: "Valid device token required"})
    end
  end
end
