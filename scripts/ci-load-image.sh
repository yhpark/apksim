#!/bin/bash
# Loads the `image` artifact of ci.yml's build job (what docker-build.sh --save and --classes wrote) for a leg's checks:
#   apksim:shipped  the image as released: a container's first launch translates the APK's classes.
#   apksim:ci       the same with the test APKs' classes translated already, as a machine that ran the app before has
#                   them. Every container starts from the image, so without this each of a leg's ~50 launches spends 6 CPU
#                   seconds on the same translation, which class-cache-fill-check.sh and dex-cache-check.sh cover.
#   scripts/ci-load-image.sh DIR   (DIR: image.tar.zst and classes.tar.zst; both are deleted once loaded)
set -euo pipefail
DIR="$1"
command -v zstd >/dev/null || { sudo apt-get update -q && sudo apt-get install -y -q zstd; }
zstd -dc "$DIR/image.tar.zst" | docker load
rm "$DIR/image.tar.zst"
docker tag apksim:ci apksim:shipped
if [[ -f "$DIR/classes.tar.zst" ]]; then
  id="$(docker create apksim:shipped)"
  zstd -dc "$DIR/classes.tar.zst" | docker cp - "$id:/opt/apksim/work/cache/"
  docker commit "$id" apksim:ci >/dev/null
  docker rm "$id" >/dev/null
  rm "$DIR/classes.tar.zst"
fi
docker run --rm --entrypoint bash apksim:ci -c 'n=$(ls /opt/apksim/work/cache/classes/*/*.pack 2>/dev/null | wc -l); echo "apksim:ci: $n class packs"'
