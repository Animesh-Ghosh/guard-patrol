# Guard Patrol

[Open the live demo](https://guard-patrol-animesh.fly.dev/)

Guard Patrol is a Rails 8 supervisor dashboard for security patrols. The full product would compare a guard’s recorded positions with their assigned beat, surface each deviation with its time and location, and let a supervisor review the evidence before deciding whether follow-up or disciplinary action is warranted.

The idea came from an attendee at Animesh Ghosh’s December 17 Proof AMA, [Product engineering at an early-stage startup: how I decide what to build first](https://proof.zeromaintenanceengineer.in/ama/animesh-dec18).

The current demo follows three simulated guards in Bengaluru’s Cubbon Park. Solid Queue records a position every five seconds, SQLite stores their history, and Turbo Streams over server-sent events update the OpenStreetMap view. It shows the latest position, a 15-minute trail, and last-seen times for stale guards. Live guard onboarding, comparison against planned beats, and supervisor review are future work.

## Dashboard screenshots

### Desktop

![Desktop supervisor dashboard with three simulated guards, labeled map markers, and a patrol roster](docs/screenshots/desktop.png)

### Mobile

<img src="docs/screenshots/mobile.png" width="390" alt="Mobile supervisor dashboard showing the patrol map, reporting count, and guard roster shortcut">

## Install and run locally

### 1. Install Ruby

Use Ruby **4.0.6**, as pinned in [.ruby-version](.ruby-version). The commands below use [Mise](https://mise.jdx.dev/getting-started.html). If you already use a Ruby version manager, activate Ruby 4.0.6 and run the commands after `--` directly.

**macOS** requires [Homebrew](https://brew.sh/). If the Xcode Command Line Tools are missing, run `xcode-select --install` and finish the installer before running the following.

```sh
brew install git mise openssl@3 libyaml gmp rust sqlite
mise install ruby@4.0.6
mise exec ruby@4.0.6 -- ruby --version
```

**Ubuntu 22.04+ or Windows with WSL Ubuntu**

```sh
sudo apt update
sudo apt install -y build-essential rustc libssl-dev libyaml-dev zlib1g-dev libgmp-dev libsqlite3-dev git curl
curl -fsSL https://mise.run | sh
"$HOME/.local/bin/mise" install ruby@4.0.6
export PATH="$HOME/.local/bin:$PATH"
mise exec ruby@4.0.6 -- ruby --version
```

See the [Rails installation guide](https://guides.rubyonrails.org/v8.1/install_ruby_on_rails.html) for setting up WSL.

### 2. Clone the repo and install Rails

```sh
git clone https://github.com/Animesh-Ghosh/guard-patrol.git
cd guard-patrol
mise exec ruby@4.0.6 -- gem install bundler -v 4.0.23 --no-document
mise exec ruby@4.0.6 -- bin/setup --skip-server
mise exec ruby@4.0.6 -- bin/rails --version
```

Setup installs the locked Rails version and the other gems, prepares both SQLite databases, and seeds three simulated patrols. Use the repository’s `bin/rails` for Rails commands. Import maps and vendored Leaflet assets handle JavaScript with no Node, Yarn, or Redis dependency.

### 3. Start the dashboard and scheduler

```sh
mise exec ruby@4.0.6 -- env SOLID_QUEUE_IN_PUMA=1 bin/dev -b 127.0.0.1
```

Open [http://127.0.0.1:3000/](http://127.0.0.1:3000/). Look for **Feed connected**, three guards in the roster, and markers moving every five seconds. Your browser needs internet access to load OpenStreetMap tiles.

For a separate worker, run `mise exec ruby@4.0.6 -- bin/jobs` in another terminal and start `bin/dev` without `SOLID_QUEUE_IN_PUMA`. Use one scheduler setup at a time. The local SQLite files are in `storage/`.

### 4. Check your changes

```sh
mise exec ruby@4.0.6 -- bin/rails test
mise exec ruby@4.0.6 -- bin/rails zeitwerk:check
```

For dashboard changes, verify that selecting a guard focuses their map trail, **Fit all guards** resets the view, and the map and roster work at phone widths. To reproduce the transport benchmark, run `mise exec ruby@4.0.6 -- bundle exec ruby script/transport_benchmark.rb`.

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

## Deploy with the Fly CLI

The Fly configuration uses one always-on Machine in Singapore (`sin`) with a persistent volume for both SQLite databases. The image prepares the databases after the volume mounts and runs Solid Queue alongside Puma. [Fly.io’s SQLite guide](https://fly.io/docs/rails/advanced-guides/sqlite3/)

The checked-in `fly.toml` targets the Guard Patrol demo. For a separate Fly app, install [flyctl](https://fly.io/docs/flyctl/install/), set `patrol_app` to a unique name, and use the example config below. For another region, change both the template’s `primary_region` and the volume command.

```sh
fly auth login
patrol_app=your-unique-guard-patrol-app
fly apps create "$patrol_app"
fly volumes create patrol_data --app "$patrol_app" --region sin --size 1
fly secrets set "SECRET_KEY_BASE=$(openssl rand -hex 64)" --app "$patrol_app"
fly deploy --config fly.toml.example --app "$patrol_app" --ha=false --remote-only
```

For later releases, rerun `fly deploy` with the same app and config. Check `/up` and confirm that the supervisor map receives new positions over HTTPS.

## License

Guard Patrol is available under the [GNU Affero General Public License v3.0](LICENSE). Vendored Leaflet keeps its [BSD license](vendor/javascript/leaflet-LICENSE.txt). Map tiles are provided by [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).
