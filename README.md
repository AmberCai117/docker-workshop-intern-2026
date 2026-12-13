# Docker optimization workshop: start with the bad version

This is a working API in an intentionally inefficient container. Your job is
to measure the baseline, improve it, and prove the API still works.
**This baseline is for local learning, not production. Use mock data only.**

## Start here

Install Docker Desktop (or Docker Engine with the Compose plugin), start it,
and have Git and curl available. You do not need Node installed for Docker.
Commands below use a macOS/Linux shell (Windows users can use WSL).

```sh
git clone https://github.com/joshnguyensoftware/docker-workshop-intern-2026.git
cd docker-workshop-intern-2026
docker compose -f docker-compose.starter.yml up --build -d
docker compose -f docker-compose.starter.yml logs app
curl --fail http://localhost:3000/health
curl --fail http://localhost:3000/items
curl --fail -X POST http://localhost:3000/items \
  -H 'Content-Type: application/json' \
  -d '{"name":"My first workshop item"}'
curl --fail http://localhost:3000/items
```

If port 3000 is busy, run `export WORKSHOP_PORT=3001` before starting Compose
and use port 3001 in curl. The container still listens on port 3000.
If startup fails, check `docker compose -f docker-compose.starter.yml logs app`.

### What is in the repo?

- `app/src/server.ts`: Express API, with TypeScript compiled into `app/dist`.
- `app/package.json` and `app/package-lock.json`: runtime and build dependencies.
- `app/test/server.test.mjs`: API, input validation, and JSON persistence check.
- `Dockerfile.starter`: full Node image, one stage, early `COPY . .`, all dependencies.
- `docker-compose.starter.yml`: no volumes or live source mounts.

Endpoints: `GET /health`, `GET /items`, `POST /items` with `{"name":"..."}`.
Names must be non-empty strings, at most 200 characters after trimming.
Items are stored in `/app/data/items.json` in Docker. The small synchronous JSON
store is for a single demo process, not concurrent replicas or production traffic.

## 1. Measure before changing anything

```sh
time docker compose -f docker-compose.starter.yml build --no-cache
time docker compose -f docker-compose.starter.yml build
docker image ls docker-workshop:starter
docker history docker-workshop:starter
docker compose -f docker-compose.starter.yml exec app \
  sh -c 'du -sh /app/app/node_modules /root/.npm; ls /app/app'
```

Record image size, cold-build time and warm-build time. The first build can
include downloading the base image; separate download time from build time
when comparing. Sizes and timings vary by architecture, network and cache.

Now change the greeting in `app/src/server.ts`, then rebuild:

```sh
time docker compose -f docker-compose.starter.yml build
docker compose -f docker-compose.starter.yml up -d
curl --fail http://localhost:3000/health
```

Watch which layers are cached. Why did editing one greeting rerun `npm ci`?
Note that `docker compose restart` alone does not rebuild or replace an image.

## 2. Prove the persistence problem

First add an item using the POST command above, then:

```sh
docker compose -f docker-compose.starter.yml restart app
curl --fail http://localhost:3000/items
docker compose -f docker-compose.starter.yml up -d --force-recreate
curl --fail http://localhost:3000/items
```

A restart keeps the same writable layer, so items survive. Recreating the
container discards that layer, so items disappear. Image rebuilds don't provide
persistence. Copying data into an image doesn't preserve later writes either.

## 3. Optimization challenges

Keep the starter files as your baseline. Copy them to `Dockerfile` and
`compose.yml`, update the copied Compose file to use `Dockerfile` and image
`docker-workshop:optimized`, then use `docker compose -f compose.yml ...`.
Stop the starter first so the two projects do not compete for port 3000:

```sh
docker compose -f docker-compose.starter.yml down
cp Dockerfile.starter Dockerfile
cp docker-compose.starter.yml compose.yml
```

Do one change at a time and repeat the measurements and curl checks.

### A. Fix dependency caching

- Copy just the package manifest and lockfile before running `npm ci`.
- Copy application source after dependency installation.
- Keep the lockfile: reproducible installs are part of the exercise.
- Change the greeting again. Does the dependency-install layer remain cached?
- Bonus: try a BuildKit cache mount for npm's download cache. How does this
  differ from caching the entire dependency-install layer?

### B. Reduce the build context

- There is intentionally **no `.dockerignore`**. What does `COPY . .` include?
- Exclude `.git`, host `node_modules`, generated `dist`, local data and logs.
- Don't exclude source or the lockfile that your build needs.
- `.gitignore` does not control Docker's build context.
- Run `docker build --progress=plain -f Dockerfile -t docker-workshop:optimized .`
  and inspect the context transfer size. Never send secrets in the build context.

### C. Choose a smaller base image

- Compare `node:24` with `node:24-bookworm-slim` and `node:24-alpine`.
- Measure, don't assume the smallest download is always the best choice.
- Alpine uses musl rather than glibc: consider native-module compatibility,
  required OS packages, and debugging tools. This API has no native database addon.
- Keep the same Node major version while comparing. For production, discuss
  pinning image digests alongside a deliberate security-update process.

### D. Try a multistage build

- What is needed to compile TypeScript, and what is needed only to run JavaScript?
- Use a build stage for `npm ci` and `npm run build`.
- Use a separate runtime stage with compiled `dist`, package metadata and
  **production-only dependencies** (`npm ci --omit=dev`, or prune in an
  appropriate dependency stage).
- Do not install only production dependencies *before* compiling: TypeScript
  and type declarations are dev dependencies.
- Leave source, tests, compiler and build caches out of the final image.
- Keep stage paths and the final `CMD` consistent; the starter uses `/app/app`.
- Use compatible dependency/runtime bases if you later add native modules.
- Compare `docker history`, image size, and all three endpoints.

### E. Make data survive replacement

In your copied Compose file, mount a named volume at the **actual data path**:

```yaml
services:
  app:
    volumes:
      - items-data:/app/data

volumes:
  items-data:
```

Merge this into the existing service; don't replace its build/ports settings.
Keep `DATA_DIR=/app/data`. Add an item, force-recreate the container, and check
that it survives. Compare a named volume with a host bind mount for data.
`down` preserves named volumes; **`down -v` deletes them and their items**.

### F. Enable live edits for development

- Mount local `./app/src` into the container's source directory (in the
  starter layout, `/app/app/src`).
- Run a development/watch command instead of the compiled production command.
  This repo provides `npm run dev` using Node 24's native TypeScript support.
- Editing the health greeting should update the response without rebuilding.
- Mounting source alone does not update compiled `dist` or restart a process.
- Avoid mounting the entire host app over container-installed dependencies.
- A runtime-only production image may not contain source or npm: use a separate
  development target/configuration rather than putting dev tooling back into it.
- Keep data persistence and source bind mounts separate; they solve different problems.

### G. Bonus runtime hygiene

- Run as a non-root user, and ensure that user can write to the data directory.
- Use an exec-form `CMD` so Node receives container signals directly.
- Consider a health check and graceful shutdown. Don't confuse image size
  improvements with application performance or reliability.

## 4. Acceptance checklist

| Check | Bad baseline | Your improved version |
| --- | --- | --- |
| Health and item endpoints work | Yes | Must remain yes |
| Image size | Record it | Record reduction |
| Clean build time | Record it | Record it |
| Source edit reruns dependency install | Yes | No |
| Compiler/dev dependencies in runtime image | Yes | No |
| Items survive container restart | Yes | Yes |
| Items survive force-recreate | No | Yes |
| Source edits appear without rebuilding (dev) | No | Yes |

Optional local check (Node 24+):

```sh
cd app
npm ci
npm test
```

You can also run the check in the starter container:

```sh
docker compose -f docker-compose.starter.yml exec app npm test
```

The test deliberately exercises bad requests and corrupt storage, so error
logs during a passing test are expected. This test checks API behavior; use the
container-recreation and live-edit exercises to verify Docker behavior.

## Cleanup

```sh
docker compose -f docker-compose.starter.yml down
# If you created the optimized files:
docker compose -f compose.yml down
# Only when you want to erase your named-volume demo data:
docker compose -f compose.yml down -v
```

Avoid global Docker prune commands on a shared machine.
