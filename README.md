# Frndstr

> [!WARNING]
> Vibe coded and unaudited. Keep the server behind [Tailscale](https://tailscale.com) or
> [Cloudflare Access](https://www.cloudflare.com/zero-trust/products/access/). Never expose it directly to the internet.

Self-hosted BeReal for you and your friends. An iOS app and a small server you run with one `docker compose up`.

<p align="center">
  <img src="docs/screenshots/moments.png" width="28%" alt="Moments">
  <img src="docs/screenshots/friends.png" width="28%" alt="Friends feed">
  <img src="docs/screenshots/journal.png" width="28%" alt="Journal">
</p>
<p align="center"><sub>Moments, Friends, Journal. Demo data from <code>server/scripts/demo.sh</code>.</sub></p>

## Features

- **Moments**: front and back camera at once, sent to the friends you pick, gone after 24 hours.
  Friends' moments from today stay locked until you've shared yours. Streaks, a shared daily moment time,
  tap to focus, pinch to resize the small photo.
- **Reactions & comments**: everyone who sees a moment shares one conversation.
- **Friends feed**: keep a moment public and your friends see it there once its 24 hours are over.
  Tap a friend to see only theirs.
- **Journal**: your moments stay on *your* iPhone as a calendar you can play back, with a private
  backup on your server.
- **Save to Photos** with caption, place and date written into the file (asks first).
- **Takeout**: one zip with your moments, public moments and their comments, plus any posts from
  before the app became moments-only.
- **Admin dashboard** in the browser: first-run setup, people (and which app build they run),
  invite codes, storage, settings.
- **Private**: invite-only, no analytics, no third-party services. The app only talks to the server you enter.

## Repository

| Path | What |
|---|---|
| `docker-compose.yml` | Runs the server from the prebuilt image. |
| `server/` | Swift (Vapor) + SQLite + ffmpeg server. See [server/README.md](server/README.md). |
| `Shared/FrndstrAPI/` | Dependency-free Swift package with the API types app and server share. |
| `Frndstr/`, `Frndstr.xcodeproj` | The iOS app (SwiftUI, iOS 26+). |
| `docs/` | [PLAN.md](docs/PLAN.md) (design, milestones, decisions) and [JOURNAL.md](docs/JOURNAL.md) (dev log). |

## Server

Any machine with Docker works: a NAS, a Raspberry Pi 5, an old laptop. No need to clone the repo; the
image `ghcr.io/kurma99/frndstr-server` (amd64 + arm64) is built by GitHub Actions.

**1. Compose file**

```sh
mkdir frndstr && cd frndstr
curl -O https://raw.githubusercontent.com/kurma99/FRNDSTR/main/docker-compose.yml
```

or write it yourself:

```yaml
services:
  frndstr:
    image: ghcr.io/kurma99/frndstr-server:latest
    restart: unless-stopped
    environment:
      DATA_DIR: /data
      INSTANCE_NAME: Frndstr        # shown in the app when connecting
      TIME_ZONE: Europe/Berlin      # fallback for anyone whose app hasn't reported a zone yet
      LOG_LEVEL: info
      # MIN_APP_BUILD: 8            # optional, see "Updating"
    ports:
      - "8080:8080"                 # change the left side for another host port
    volumes:
      - ./data:/data                # database + all media: back this up
```

**2. Start**

```sh
mkdir -p data && sudo chown 1001:1001 data   # Linux only: the server runs as uid 1001
docker compose up -d
```

**3. Set up**

1. Open `http://<server>:8080/` and create the admin account (first start only).
2. Make it reachable privately:
   - **Tailscale:** add the machine to your tailnet. HTTPS without certificates: `tailscale serve --bg 8080`.
   - **Cloudflare:** a [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/)
     to `http://localhost:8080`, protected by Access, plus a service token for the app.
3. Create invite codes for your friends in the dashboard.
4. Back up `data/` (SQLite database + all media). That's everything.

**Logs:** `docker compose logs -f`

### Updating

```sh
docker compose pull && docker compose up -d
```

Update the server only once the matching app build is available in TestFlight. Each server version
knows the oldest app build it supports and shows older apps a "Please update" screen, so nobody runs a
half-working app. If the server went out too early, set `MIN_APP_BUILD` to the previous build and run
`docker compose up -d` again. Admins can require an even newer build in the dashboard.

To build the image from source: clone the repo, `cd server && docker compose up -d --build`.

## App

Not on the App Store. Open `Frndstr.xcodeproj`, set **your own** team and bundle identifier under
*Signing & Capabilities*, and run it on your iPhone or ship it to your friends through TestFlight.
On first launch, enter the server address and an invite code: `box.tailnet.ts.net`, `100.x.y.z:8080`,
or your Cloudflare tunnel address plus service token. No need for `http://`: the app tries https first and
falls back to http, and it forgives typos like `http:/` or a pasted dashboard link. A proxy that wants its
own headers (e.g. an API key) gets them via **Custom headers**. Or tap **Try the demo** to look around
without a server.

Plain HTTP is allowed on purpose (`NSAllowsArbitraryLoads`) so Tailscale IPs work without certificates;
traffic inside a tailnet is encrypted anyway.

## Development

```sh
cd server && swift test            # needs ffmpeg (brew install ffmpeg)
cd Shared/FrndstrAPI && swift test
```

On macOS, use Xcode's toolchain and keep build files out of iCloud-synced folders:
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --scratch-path /tmp/frndstr-build/server`.

App tests run in Xcode (⌘U). The UI tests need the demo server: `server/scripts/demo.sh`
(port 8090, sign in as `demo` / `demodemo`; `--reset` for fresh data).

CI runs the server and API tests on Linux for every push and publishes the Docker image from `main`
and from `v*` tags (`.github/workflows/`).

## License

[MIT](LICENSE): do what you like, no warranty.
