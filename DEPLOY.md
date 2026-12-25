# Deploying Omni Hub

Omni Hub is a read-only HTTP registry for Omni plugins. This guide takes it from
`localhost:8000` to a public HTTPS address with a real database, and turns `/mcp`
into an MCP endpoint that any AI client can connect to.

## What you need

- **A PostgreSQL database.** [Neon](https://neon.tech) has a free tier, no card, and gives
  you a pooled connection string in about two minutes.
- **A host that builds a Dockerfile and gives you a public domain.** [Render](https://render.com)
  works on a free tier without a credit card; Hugging Face Spaces, Railway, Fly.io and
  Cloud Run work as well. (Koyeb is no longer the recommendation: Mistral AI bought the
  company in February 2026, so the platform is being folded into Mistral Compute.)

## 1. Database (Neon)

1. Sign up at <https://console.neon.tech> and create a project named `omni-hub`
   (free plan, region near your users).
2. Copy the **pooled** connection string and append `?sslmode=require`:

   ```
   postgresql+psycopg://USER:PASSWORD@HOST/omni_hub?sslmode=require
   ```

   The driver name matters: the app uses `psycopg` (v3), not `psycopg2`.

## 2. Deploy the image

The image runs `alembic upgrade head` before starting uvicorn, so the schema is created
on the first boot. No separate migration job is needed.

### Render

1. Sign up at <https://render.com> — no credit card needed for the free tier.
2. **New → Web Service** → connect the public repository `Fall1ar/Omni-Hub` → branch `main`.
3. Runtime: **Docker**. Dockerfile path: `./Dockerfile`, context: `./`.
4. Health check path: `/health`. Instance type: **Free** (512 MB).
5. Environment: `DATABASE_URL` = the Neon string from step 1.
6. **Deploy.** You get `https://<service>.onrender.com`.

The free instance sleeps after 15 minutes without traffic and wakes in about a minute,
so the first MCP request after a pause is slow. For an always-on instance use a paid
plan.

Same thing through the API (what the deployment script does):

```bash
curl -s -X POST https://api.render.com/v1/services \
  -H "Authorization: Bearer $RENDER_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "type": "web_service",
    "name": "omni-hub",
    "ownerId": "<workspace id>",
    "repo": "https://github.com/Fall1ar/Omni-Hub",
    "branch": "main",
    "autoDeployTrigger": "commit",
    "envVars": [{"key": "DATABASE_URL", "value": "postgresql+psycopg://..."}],
    "serviceDetails": {
      "plan": "free",
      "region": "oregon",
      "healthCheckPath": "/health",
      "runtime": "docker",
      "envSpecificDetails": {"dockerfilePath": "./Dockerfile", "dockerContext": "./"}
    }
  }'
```

Check it: `curl https://<domain>/health` → `{"status":"ok"}`, and `/docs` opens the API reference.

### Redeploy after the old service was removed

If the previous `omni-hub` web service on Render was deleted, create it again with
[scripts/deploy-render.sh](scripts/deploy-render.sh) (it creates the service when no
`RENDER_SERVICE_ID` is given, waits for the deploy to go live, then checks `/health`,
`/api/stats` and `/mcp`):

```bash
RENDER_API_KEY=<your-render-api-key> \
NEON_DATABASE_URL='postgresql+psycopg://USER:PASSWORD@HOST/omni_hub?sslmode=require' \
RENDER_OWNER_ID=<render-workspace-id> \
./scripts/deploy-render.sh
```

`RENDER_OWNER_ID` is the workspace ID from your Render dashboard (the part of the URL
after `dashboard.render.com/`). To redeploy an existing service instead of creating a
new one, pass `RENDER_SERVICE_ID=<srv-...>` and `RENDER_OWNER_ID` becomes unnecessary.

### Hugging Face Spaces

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

### Fly.io (recommended for an always-on marketplace)

Fly runs Docker images as-is, keeps machines on (no 15-minute sleep), and gives you a
stable public URL plus free custom domains. A `shared-cpu-1x` / 256 MB machine is about
$2.19/month at full uptime, well inside the free plan's $5 of monthly usage.

1. Install the CLI and log in: `brew install flyio-flyctl` / `curl -L https://fly.io/install.sh | sh`, then `flyctl auth login`.
2. From the repository root: `flyctl launch --dockerfile Dockerfile --no-deploy` (it generates `fly.toml`).
3. Set the database and secrets: `flyctl secrets set DATABASE_URL='postgresql+psycopg://...?sslmode=require'`.
4. Deploy: `flyctl deploy`. Open the printed URL and check `/health` returns `{"status":"ok"}`.
5. Add the domain in the Fly dashboard if you do not use the `*.fly.dev` name.

Keep `fly.toml` minimal: `internal_port = 8000`, a health check on `/health`, and
`min_machines_running = 1` so the app is always reachable.

### Oracle Cloud Always Free (truly free, always on, more setup)

Oracle's Always Free tier includes Ampere A1 ARM capacity (up to 4 OCPU / 24 GB) and a
small AMD VM, with no sleep. Good if you want zero cost and are fine with server admin.

1. Create a free-tier account, then create an Ampere A1 instance (Ubuntu, 2 OCPU / 1 GB is enough for the Hub).
2. Install Docker, clone `Fall1ar/Omni-Hub`, and run `docker compose up -d --build` (it starts the API and PostgreSQL).
3. Open ports 80/443 in the VCN security list and put Caddy or nginx in front for TLS and a custom domain.
4. Point `DATABASE_URL` at the bundled PostgreSQL or at Neon; keep `alembic upgrade head` in the start command (the Dockerfile already does).

Caveat: Oracle capacity for A1 instances is sometimes unavailable, and you own patching,
backups and the web server. For a solo marketplace that stays up, Fly is usually less work.

### Railway, Render, HF Spaces

- Railway Free: `$5` of usage per month but the service sleeps after 5-10 minutes without
  traffic, and managed PostgreSQL requires Hobby ($5/month). Fine for a demo, not for a
  marketplace that must be reachable at any moment.
- Render Free: sleeps after ~15 minutes without traffic; the first request takes a minute.
  Acceptable for the landing page, not for an always-on API.
- Hugging Face Spaces: free Docker Spaces, but they sleep after inactivity and have limited
  resources. Good for a static landing page, weaker for a long-running MCP endpoint.

The image, the `DATABASE_URL` variable and port `8000` are the same across all of them.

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
