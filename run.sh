#!/usr/bin/env bash
set -euo pipefail

WS="${1:-$(pwd)}"

docker run --rm -it \
  --user "$(id -u):$(id -g)" \
  -e HOME=/home/dev \
  -v "${WS}:/work" \
  -v "${HOME}/.cache/zephyr-ccache:/ccache" \
  -v "${HOME}/.cache/pip:/home/dev/.cache/pip" \
  --workdir /work \
  --device /dev/bus/usb:/dev/bus/usb \
  --group-add dialout \
  zephyr-env

