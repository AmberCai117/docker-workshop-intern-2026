# Docker optimization workshop

This repo has a small working API inside a deliberately **bad** Docker image.

**Your challenge:** make the image as **small** as possible and make it
**build and start as fast** as possible, without breaking the API.

## 1. Run the bad version

You need Docker Desktop (or Docker Engine), Git and curl. You don't need Node.

```sh
git clone https://github.com/joshnguyensoftware/docker-workshop-intern-2026.git
cd docker-workshop-intern-2026
docker compose -f docker-compose.starter.yml up --build -d
curl http://localhost:3000/health
curl http://localhost:3000/items
curl -X POST http://localhost:3000/items -H 'Content-Type: application/json' -d '{"name":"test"}'
docker compose -f docker-compose.starter.yml down
```

If port 3000 is busy, use another port, e.g. `export WORKSHOP_PORT=3001`.

## 2. Measure the baseline

Write these numbers down. They're what you're trying to beat.

```sh
# Image size
docker build -f Dockerfile.starter -t docker-workshop:starter .
docker image ls docker-workshop:starter

# Clean build time
time docker build --no-cache -f Dockerfile.starter -t docker-workshop:starter .

# Rebuild time after a code change: edit the message in app/src/server.ts, then
time docker build -f Dockerfile.starter -t docker-workshop:starter .

# Startup time (from `docker run` to /health responding)
time sh -c 'docker run -d --rm --name speedtest -p 3000:3000 docker-workshop:starter >/dev/null;
  until curl -sf localhost:3000/health >/dev/null; do sleep 0.1; done'
docker rm -f speedtest
```

Use `docker history docker-workshop:starter` to see which layers are big.

## 3. Optimize it

`Dockerfile.optimised` and `docker-compose.optimised.yml` start as copies of
the starter files. Leave the starter files alone and edit the optimised ones.

```sh
docker build -f Dockerfile.optimised -t docker-workshop:optimised .
docker compose -f docker-compose.optimised.yml up --build -d   # runs on port 3001

# See exactly what you've changed
diff Dockerfile.starter Dockerfile.optimised
```

Re-run the measurements above with `-f Dockerfile.optimised` and
`docker-workshop:optimised`. Change one thing at a time so you can see what
helped.

Things to look into:

- **Base image:** the starter uses `node:24` (full Debian with build tools).
  Try `node:24-slim` and `node:24-alpine`. How much smaller is each?
- **Multistage build:** TypeScript and type definitions are only needed to
  *compile* the app. Build in one stage, then copy only `dist/` and production
  dependencies (`npm ci --omit=dev`) into a clean final stage.
- **Layer order / caching:** the starter runs `COPY . .` before `npm ci`, so
  any code change reinstalls every dependency. Copy `package.json` and
  `package-lock.json` first, run `npm ci`, *then* copy the source.
- **`.dockerignore`:** there isn't one. Keep `.git`, `node_modules`, `dist`
  and other clutter out of the build context.
- **Leftovers:** the npm cache, source code and tests all end up in the final
  image. Does the running app need any of them?
- **Startup:** the starter runs `node` directly, which is fast. Don't make it
  slower (for example by starting through `npm start`, which adds an extra
  process and delay).

## 4. Check it still works

```sh
docker run -d --rm --name check -p 3000:3000 docker-workshop:optimised
curl http://localhost:3000/health
curl -X POST http://localhost:3000/items -H 'Content-Type: application/json' -d '{"name":"still works"}'
curl http://localhost:3000/items
docker rm -f check
```

## Scoreboard

| | Starter | Yours |
| --- | --- | --- |
| Image size | | |
| Clean build time | | |
| Rebuild after code change | | |
| Startup time | | |

## Cleanup

```sh
docker rm -f speedtest check 2>/dev/null
docker compose -f docker-compose.optimised.yml down
docker image rm docker-workshop:starter docker-workshop:optimised
```
