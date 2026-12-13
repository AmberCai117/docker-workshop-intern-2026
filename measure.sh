#!/usr/bin/env bash
# Usage: ./measure.sh [starter|optimised]
# Change the host port with: PORT=3005 ./measure.sh optimised
set -euo pipefail
cd "$(dirname "$0")"

variant=${1:-starter}
case $variant in starter|optimised) ;; *) echo "usage: $0 [starter|optimised]" >&2; exit 1 ;; esac
file=Dockerfile.$variant image=docker-workshop:$variant name=measure-$variant
port=${PORT:-3000} src=app/src/server.ts log=$(mktemp)
TIMEFORMAT=%R

# Prints the seconds a command took; shows its output and stops if it fails.
timed() {
  local s
  s=$({ time "$@" >"$log" 2>&1; } 2>&1) || { cat "$log" >&2; echo "FAILED: $*" >&2; return 1; }
  echo "$s"
}

cleanup() {
  [ -f "$src.bak" ] && mv "$src.bak" "$src"
  docker rm -f "$name" >/dev/null 2>&1 || true
  rm -f "$log"
}
trap cleanup EXIT

if curl -s -o /dev/null "localhost:$port"; then
  echo "Port $port is already in use (is the compose app running?). Stop it or set PORT=<free port>." >&2
  exit 1
fi

echo "1/3 Clean build of $file (no cache)..."
clean=$(timed docker build --no-cache -f "$file" -t "$image" .)

echo "2/3 Rebuild after a code change..."
cp "$src" "$src.bak"
echo "// rebuild $(date +%s)" >> "$src"
rebuild=$(timed docker build -f "$file" -t "$image" .)
mv "$src.bak" "$src"

echo "3/3 Startup time (docker run until /health responds)..."
docker rm -f "$name" >/dev/null 2>&1 || true
startup=$(timed sh -c "docker run -d --rm --name $name -p $port:3000 $image &&
  i=0; until curl -sf localhost:$port/health; do i=\$((i+1)); [ \$i -gt 300 ] && exit 1; sleep 0.1; done")

size=$(docker image ls "$image" --format '{{.Size}}')

echo
echo "Results for $variant"
printf '  %-28s %s\n' "Image size" "$size" \
  "Clean build time" "${clean}s" \
  "Rebuild after code change" "${rebuild}s" \
  "Startup time" "${startup}s"
