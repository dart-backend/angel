# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### New in 10.0.0

* **Metrics:** `PrometheusMetrics` measures the duration of requests, those in progress and the Dart process. `ignore` leaves out requests such as health checks. Add your own metrics to `registry`
* **Middleware:** `configureServer` measures every request. Configure it before other routes, or it warns
* **Serving:** `serve` answers `GET /metrics` on a server of its own. `handler` serves them on a route of the app, and `collect` gives them as text
