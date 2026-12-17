# Guard Patrol

A public Rails 8 supervisor demo showing three simulated security patrols in Bengaluru’s Cubbon Park. Leaflet draws the latest position and 15 minutes of recorded trail on OpenStreetMap. Solid Queue records a point per guard every five seconds. Turbo Streams updates the map over one server-sent event connection per dashboard.

## Run locally

Use Ruby 4.0.6 and Bundler 4.0.23.

```sh
bin/setup --skip-server
SOLID_QUEUE_IN_PUMA=1 bin/dev -b 127.0.0.1
```

Open [the local dashboard](http://127.0.0.1:3000/). Rails import maps load the bundled JavaScript and Leaflet assets. The OpenStreetMap tiles load from the internet.

To run the scheduler in a separate terminal, start `bin/jobs` and run `bin/dev` without `SOLID_QUEUE_IN_PUMA`. Guard positions and queue state are stored in separate SQLite files under `storage/`.

```sh
bin/rails test
bundle exec ruby script/transport_benchmark.rb
```

## SSE versus Action Cable

The loopback benchmark inserted ten batches of three points into a fresh SQLite database for each sample. It compared the dashboard’s per-connection SSE polling with a single SQLite poller broadcasting identical Turbo Stream messages through Action Cable. Both used a 500 ms poll interval. The benchmark used 64 Puma threads and one batch every 750 ms to sample delivery across the polling interval. The demo uses 16 Puma threads with 12 concurrent SSE slots.

| Transport | Viewers | p50 delivery (ms) | p95 delivery (ms) | Mean sampled CPU | Peak RSS (MiB) | Peak threads | Missed | Dashboard p95 (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| SSE | 1 | 30.2 | 285.0 | 6.8% | 96.5 | 72 | 0 | 31.9 |
| Action Cable | 1 | 237.9 | 484.9 | 7.3% | 98.9 | 81 | 0 | 27.5 |
| SSE | 10 | 272.4 | 503.1 | 8.0% | 99.0 | 81 | 0 | 27.0 |
| Action Cable | 10 | 248.5 | 491.0 | 7.9% | 99.4 | 90 | 0 | 34.5 |
| SSE | 50 | 258.8 | 502.5 | 9.9% | 106.3 | 121 | 0 | 45.4 |
| Action Cable | 50 | 255.9 | 499.7 | 11.1% | 109.7 | 97 | 0 | 32.9 |

The measurements represent a single short local run. Poll phase affects the low-viewer results. Polling dominated delivery time. At 50 viewers, Action Cable used 24 fewer threads. The SSE dashboard reserves four Puma threads for ordinary requests and resumes from the last applied position ID after reconnecting.

## Fly.io preparation

`fly.toml.example` describes one always-on Machine with a persistent volume for both SQLite databases. The image prepares the databases after the volume mounts and starts Solid Queue alongside Puma. Provisioning and deployment are pending local review.
