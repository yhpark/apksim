#!/bin/bash
# Loads the `image` artifact of ci.yml's build job (what docker-build.sh --save and --classes wrote) for a leg's checks:
#   apksim:shipped  the image as released: a container's first launch translates the APK's classes.
#   apksim:ci       the same with the test APKs' classes translated already, as a machine that ran the app before has
#                   them. Every container starts from the image, so without this each of a leg's ~50 launches spends 6 CPU
#                   seconds on the same translation, which class-cache-fill-check.sh and dex-cache-check.sh cover.
#   scripts/ci-load-image.sh --artifact NAME   that artifact of this workflow run (image.tar.zst and classes.tar.zst), read
#                                              into Docker as it downloads (ci-fetch-artifact.py; GH_TOKEN)
#   scripts/ci-load-image.sh DIR               the two files, already here
set -euo pipefail
usage="usage: ci-load-image.sh --artifact NAME | DIR"
if [[ "${1:?$usage}" == --artifact ]]; then
  NAME="${2:?$usage}"
  file() { "$(dirname "$0")/ci-fetch-artifact.py" "$NAME" "$1"; }
else
  DIR="$1"
  file() { cat "$DIR/$1"; }
fi
command -v zstd >/dev/null || { sudo apt-get update -q && sudo apt-get install -y -q zstd; }
file image.tar.zst | zstd -dc | docker load
docker tag apksim:ci apksim:shipped
id="$(docker create apksim:shipped)"
file classes.tar.zst | zstd -dc | docker cp - "$id:/opt/apksim/work/cache/"
docker commit "$id" apksim:ci >/dev/null
docker rm "$id" >/dev/null
docker run --rm --entrypoint bash apksim:ci -c 'n=$(ls /opt/apksim/work/cache/classes/*/*.pack 2>/dev/null | wc -l); echo "apksim:ci: $n class packs"'
