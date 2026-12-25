# Deploying Omni Hub

Omni Hub is a read-only HTTP registry for Omni plugins. This guide takes it from
`localhost:8000` to a public HTTPS address with a real database, and turns `/mcp`
into an MCP endpoint that any AI client can connect to.

## What you need

- **A PostgreSQL database.** [Neon](https://neon.tech) has a free tier, no card, and gives
  you a pooled connection string in about two minutes.
- **A host that builds a Dockerfile and gives you a public domain.** The recommended
  option is [Oracle Cloud Always Free](https://www.oracle.com/cloud/free/): an Ampere A1
  ARM VM with no sleep and no monthly fee. Render free and Hugging Face Spaces also work
  but go to sleep after inactivity, so they suit a demo rather than an always-on marketplace.
  (Koyeb is no longer the recommendation: Mistral AI bought the company in February 2026,
  so the platform is being folded into Mistral Compute.)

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

### Oracle Cloud Always Free (recommended)

Oracle's Always Free tier includes Ampere A1 ARM capacity (up to 4 OCPU / 24 GB) and a
small AMD VM, with no sleep and no monthly fee. This is the recommended host for the Hub:
one Docker container, a stable public URL and a custom domain, with no platform-level
sleep that would interrupt an always-on marketplace.

1. Create a free-tier account, then create an Ampere A1 instance (Ubuntu, 2 OCPU / 1 GB is enough for the Hub).
2. Install Docker, clone `Fall1ar/Omni-Hub`, and run `docker compose up -d --build` (it starts the API and PostgreSQL).
3. Open ports 80/443 in the VCN security list and put Caddy or nginx in front for TLS and a custom domain.
4. Point `DATABASE_URL` at the bundled PostgreSQL or at Neon; the Dockerfile already runs `alembic upgrade head` before uvicorn.

Check it: `curl https://<your-domain>/health` → `{"status":"ok"}`, and `/docs` opens the API reference.

Caveat: Oracle capacity for A1 instances is sometimes unavailable, and you own patching,
backups and the web server. Keep a backup of the PostgreSQL volume.

**If the instance is gone**, create a new Ampere A1 instance, install Docker, clone the
repo, and run `docker compose up -d --build` again, then reopen 80/443 in the VCN
security list and re-point Caddy or nginx.

### Render (alternative)

1. Sign up at <https://render.com> — no credit card needed for the free tier.
2. **New → Web Service** → connect the public repository `Fall1ar/Omni-Hub` → branch `main`.
3. Runtime: **Docker**. Dockerfile path: `./Dockerfile`, context: `./`.
4. Health check path: `/health`. Instance type: **Free** (512 MB).
5. Environment: `DATABASE_URL` = the Neon string from step 1.
6. **Deploy.** You get `https://<service>.onrender.com`.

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
