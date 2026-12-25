# Deploying Omni Hub

Omni Hub is a read-only HTTP registry for Omni plugins. This guide takes it from
`localhost:8000` to a public HTTPS address with a real database, and turns `/mcp`
into an MCP endpoint that any AI client can connect to.

## What you need

- **A PostgreSQL database.** [Neon](https://neon.tech) has a free tier, no card, and gives
  you a pooled connection string in about two minutes.
- **A host that builds a Dockerfile and gives you a public domain.** With no budget the
  realistic options are the truly free tiers: **Render Free** (no card, sleeps 15 min),
  **Hugging Face Spaces** (no card, sleeps), or **Railway** ($5/mo free credit, sleeps).
  None of them stay awake 24/7 for free — that is the honest limit of zero-budget hosting.
  Fly.io and Oracle Cloud Always Free are listed below as paid/credit alternatives.
  (Koyeb is no longer the recommendation: Mistral AI bought the company in February 2026,
  so the platform is being folded into Mistral Compute.)

## 1. Database (Neon)

1. Sign up at <https://console.neon.tech> and create a project named `omni-hub`
   (free plan, region near your users).
2. Copy the **pooled** connection string and append `?sslmode=require` (required — without it psycopg fails with a certificate permission error):

   ```
   postgresql+psycopg://USER:PASSWORD@HOST/omni_hub?sslmode=require
   ```

   The driver name matters: the app uses `psycopg` (v3), not `psycopg2`.

## 2. Deploy the image

The image runs `alembic upgrade head` before starting uvicorn, so the schema is created
on the first boot. No separate migration job is needed.

### How the image behaves

The container starts as `root` only long enough to fix the ownership of `/data` (Fly
volumes are root-owned) and then drops to the unprivileged `appuser` via `setpriv`.
The default `DATABASE_URL` is `sqlite:////data/omni_hub.db`, so `docker run` works without
any secrets; without a volume that file is ephemeral and disappears with the container.
For anything persistent set `DATABASE_URL` to Neon (recommended) or mount a volume at
`/data` and keep the SQLite URL.

`/ready` checks the database, `/health` only checks that the process answers.

### Render (recommended for zero budget)

Fly runs this Docker image as-is and gives it a public URL plus a custom domain. The free
plan starts with a small welcome credit and needs no payment to try it; when the credit is
spent the machine stops (or moves to the paid plan). The app is a single container on port
`8000`, so there is nothing else to provision.

1. Install the CLI and log in:
   ```bash
   curl -L https://fly.io/install.sh | sh
   flyctl auth login
   ```
2. From the repository root create the app and `fly.toml`:
   ```bash
   flyctl launch --dockerfile Dockerfile --no-deploy
   ```
3. Set the database secret:
   ```bash
   flyctl secrets set DATABASE_URL='postgresql+psycopg://USER:PASSWORD@HOST/omni_hub?sslmode=require'
   ```
4. Deploy and watch it come up:
   ```bash
   flyctl deploy
   flyctl status
   ```
5. Open the printed `https://<app>.fly.dev` URL and check:
   - `/health` returns `{"status":"ok"}` — the process is up;
   - `/ready` returns `{"status":"ready"}` — the database is reachable and migrated;
   - `/api/stats` returns counters (it starts at zero until you import plugins);
   - `/mcp` answers an MCP `initialize` handshake.

   Fly uses `/ready` as its health check, so traffic is not sent to a machine whose
   database is unreachable. `/health` stays for liveness and for the image's own
   `HEALTHCHECK`. Add a custom domain in the Fly dashboard if you want one.

`fly.toml` from `flyctl launch` is enough for this image: it must keep `internal_port = 8000`,
use `Dockerfile`, and health-check `/ready`. Set `min_machines_running = 0`
(and let it scale to zero) if you want the free machine to sleep when there is no traffic;
set `min_machines_running = 1` only if you accept that it stays billed.

Caveat: the free plan is a credit, not an unlimited always-on box. For a marketplace that
must be reachable at any moment, plan on a paid machine or on Oracle Always Free.

If you skip Neon and run SQLite instead, note that Fly's filesystem is wiped on every
deploy and restart, so a plain `./omni_hub.db` would lose the registry. Mount a volume and
point the app at it:

```bash
flyctl volumes create omni-hub-data --size 1 --region iad
```

then add a top-level `[[mounts]]` block to `fly.toml` (it is not part of `[http_service]`):

```toml
[[mounts]]
  source = "omni-hub-data"
  destination = "/data"
```

and set `DATABASE_URL=sqlite:////data/omni_hub.db`. Migrations still run on boot, and
`/ready` starts passing once the schema exists.

### Fly.io (alternative — needs a card eventually)

1. Sign up at <https://render.com> — no credit card needed for the free tier.
2. **New → Web Service** → connect the public repository `Fall1ar/Omni-Hub` → branch `main`.
3. Runtime: **Docker**. Dockerfile path: `./Dockerfile`, context: `./`.
4. Health check path: `/health`. Instance type: **Free** (512 MB).
5. Environment: `DATABASE_URL` = the Neon string from step 1.
6. **Deploy.** You get `https://<service>.onrender.com`.

**If the deploy fails with `could not open certificate file ... postgresql.crt: Permission denied`:**
the connection string is missing `?sslmode=require`. Add it to `DATABASE_URL` in Render's
Environment tab and redeploy. The Docker image also sets `PGSSLMODE=require` and `HOME=/app`
as a safety net.

The free instance sleeps after 15 minutes without traffic and wakes in about a minute,
so the first MCP request after a pause is slow. For an always-on instance use a paid
plan.

### Hugging Face Spaces (alternative)

1. Create a Space: <https://huggingface.co/new-space> → SDK **Docker**, hardware CPU basic (free).
2. Point it at `Fall1ar/Omni-Hub`.
3. Spaces expects YAML front matter at the top of the repository `README.md`:

   ```yaml
   ---
   title: Omni Hub
   emoji: 🧭
   colorFrom: indigo
   colorTo: gray
   sdk: docker
   app_port: 8000
   pinned: false
   ---
   ```

4. Add `DATABASE_URL` as a Space **secret**, not a variable.
5. The root `Dockerfile` is the one Spaces builds.

### Railway (alternative)

Railway Free gives `$5` of usage per month but the service sleeps after 5-10 minutes
without traffic, and managed PostgreSQL requires Hobby ($5/month). Fine for a demo, not
for a marketplace that must be reachable at any moment.

The image, the `DATABASE_URL` variable and port `8000` are the same across all of them.
### Free plan behavior you should expect

The Fly free plan is a small credit, not an unlimited always-on box:

- The machine stops when the credit is spent (and `min_machines_running = 0` lets it
  scale to zero when nobody calls it), so the first request after idle may take a few
  seconds.
- You keep the app and its settings; no payment is needed to start, but the plan does
  not include always-on billing-free uptime forever.
- If you need a marketplace that must answer at any moment, either pay for a small
  always-on machine or move to Oracle Cloud Always Free (a real VM with no sleep).

## 3. Fill the registry

The registry starts empty. Import plugins from a local folder (for example the
`plugins/` directory of the Omni repository):

```bash
python -m app.importer --plugins-dir path/to/plugins
```

Run it locally against the same database (put `DATABASE_URL` in `.env` first), or as a
one-off job on the host.

## 4. MCP endpoint

The Hub speaks MCP over streamable HTTP on the same domain, at `/mcp`:

```bash
claude mcp add --transport http omni-hub https://<domain>/mcp
```

| Tool | What it does |
|---|---|
| `search_plugins` | Search the registry by name or description, filter by type |
| `get_plugin` | Full plugin card: author, license, permissions, versions, entrypoints |
| `hub_stats` | Plugin, version and collection counters |
| `list_collections` | Curated plugin bundles |

By default the server accepts any Host header. Lock it down with
`MCP_ALLOWED_HOSTS=omni-hub.example.com` (comma separated) — after that only those hosts
are served.

## 5. Landing page

`site/index.html` is a single-file landing page for the project. It reads the live registry,
so set the Hub address at the top of the file:

```js
const HUB_URL = "https://omni-hub.example.com";
```

Publish it as a static site (GitHub Pages, Cloudflare Pages, or the same host).
