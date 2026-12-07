defmodule RegentsWeb.StatusPage do
  @moduledoc "Read-only public system status page for `regents.sh/status`."

  use Phoenix.Component

  alias RegentsWeb.StatusFeed

  attr :feed, :any, required: true

  def page(assigns) do
    assigns =
      assign(assigns,
        fallback_url: StatusFeed.fallback_url(),
        json_url: StatusFeed.json_url()
      )

    ~H"""
    <main id="system-status" class="status-page" aria-labelledby="status-title">
      <header class="status-page__header">
        <div class="status-page__header-line">
          <nav aria-label="Breadcrumb">
            <ol class="status-page__crumbs">
              <li><a href="/about">Company</a></li>
              <li>
                <Regent.Icons.icon name="chevron-right" />
                <span aria-current="page">System Status</span>
              </li>
            </ol>
          </nav>

          <a
            class="status-page__mirror"
            href={@fallback_url}
            target="_blank"
            rel="noopener noreferrer"
          >
            <Regent.Icons.icon name="globe" />
            <span>Independent mirror</span>
          </a>
        </div>

        <h1 id="status-title">System Status</h1>
        <p>Live uptime across Regents Labs services, monitored independently.</p>
      </header>

      <%= case @feed do %>
        <% {:ok, status} -> %>
          <section
            class={"status-banner status-banner--#{status.status}"}
            aria-live="polite"
          >
            <span class={"status-dot status-dot--lg status-dot--#{status.status}"} aria-hidden="true"></span>
            <div class="status-banner__copy">
              <h2>{status.label}</h2>
              <p>
                Last checked {format_checked_at(status.checked_at)} · Updated every minute
              </p>
            </div>
          </section>

          <section class="status-panel" aria-label="Service availability">
            <header class="status-panel__head">
              <h2>Services</h2>
              <span>Last {status.window_hours} hours</span>
            </header>

            <ul class="status-services">
              <li :for={service <- status.services} class="status-service">
                <div class="status-service__head">
                  <div class="status-service__identity">
                    <h3>
                      <a :if={service.url} href={service.url} rel="noopener noreferrer">
                        {service.name}
                      </a>
                      <span :if={!service.url}>{service.name}</span>
                    </h3>
                    <p :if={service.summary != ""}>{service.summary}</p>
                  </div>

                  <div class="status-service__meta">
                    <span class="status-service__uptime">
                      {format_uptime(service.uptime_percent)}
                    </span>
                    <span class={"status-pill status-pill--#{service.status}"}>
                      <span class={"status-dot status-dot--#{service.status}"} aria-hidden="true"></span>
                      {service.label}
                    </span>
                  </div>
                </div>

                <div
                  :if={service.history != []}
                  class="status-bars"
                  role="img"
                  aria-label={"#{service.name}: #{service.label}, #{format_uptime(service.uptime_percent)} over the last #{status.window_hours} hours"}
                >
                  <span
                    :for={bucket <- service.history}
                    class={"status-bar status-bar--#{bucket.status}"}
                    title={bucket_title(bucket)}
                  ></span>
                </div>
              </li>
            </ul>

            <div class="status-panel__axis">
              <span>{status.window_hours} hours ago</span>
              <div class="status-legend" aria-hidden="true">
                <span><i class="status-dot status-dot--operational"></i>Operational</span>
                <span><i class="status-dot status-dot--degraded"></i>Degraded</span>
                <span><i class="status-dot status-dot--outage"></i>Outage</span>
                <span><i class="status-dot status-dot--no_data"></i>No data</span>
              </div>
              <span>Now</span>
            </div>
          </section>
        <% {:error, :unavailable} -> %>
          <section class="status-banner status-banner--checking" aria-live="polite">
            <span class="status-dot status-dot--lg status-dot--checking" aria-hidden="true"></span>
            <div class="status-banner__copy">
              <h2>Live status feed temporarily unavailable</h2>
              <p>
                Check the independent mirror directly at
                <a href={@fallback_url} target="_blank" rel="noopener noreferrer">
                  sentinel.regents.sh/status
                </a>
                while the feed reconnects.
              </p>
            </div>
          </section>
      <% end %>

      <footer class="status-page__note">
        <p>
          Read-only public availability · Independent fallback hosted separately at
          <a href={@fallback_url} target="_blank" rel="noopener noreferrer">
            sentinel.regents.sh/status
          </a>
        </p>
        <a
          class="status-page__json"
          href={@json_url}
          target="_blank"
          rel="noopener noreferrer"
        >
          JSON feed <Regent.Icons.icon name="arrow-right" />
        </a>
      </footer>
    </main>
    """
  end

  defp format_checked_at(nil), do: "recently"

  defp format_checked_at(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, dt, 0} -> Calendar.strftime(dt, "%b %-d, %H:%M UTC")
      _ -> "recently"
    end
  end

  defp format_uptime(nil), do: "Collecting"

  defp format_uptime(pct) when is_number(pct) do
    :erlang.float_to_binary(pct * 1.0, decimals: 1) <> "% uptime"
  end

  defp bucket_title(%{hour: iso, status: status}) do
    label =
      case status do
        "operational" -> "Operational"
        "degraded" -> "Degraded"
        "outage" -> "Outage"
        _ -> "No data"
      end

    case DateTime.from_iso8601(iso) do
      {:ok, dt, 0} -> "#{Calendar.strftime(dt, "%b %-d, %H:00 UTC")} — #{label}"
      _ -> label
    end
  end
end
