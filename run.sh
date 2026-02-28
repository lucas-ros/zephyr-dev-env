#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

WS="${1:-$(pwd)}"
IMAGE="${IMAGE:-zephyr-env}"
DOCKERFILE="${DOCKERFILE:-Dockerfile.zephyr}"
DOCKERFILE_PATH="${DOCKERFILE}"

if [[ "${DOCKERFILE_PATH}" != /* ]]; then
  DOCKERFILE_PATH="${SCRIPT_DIR}/${DOCKERFILE_PATH}"
fi

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERROR: command not found: $1" >&2
    exit 1
  fi
}

need_cmd docker

if ! docker image inspect "${IMAGE}" >/dev/null 2>&1; then
  echo ">>> Docker image '${IMAGE}' not found locally; building..."
  docker build \
    -t "${IMAGE}" \
    -f "${DOCKERFILE_PATH}" \
    --build-arg UID="$(id -u)" \
    --build-arg GID="$(id -g)" \
    "${SCRIPT_DIR}"
fi

# Pegue o GID do grupo que dá acesso ao serial no HOST (geralmente dialout)
DIALOUT_GID="$(
  getent group dialout | awk -F: '{print $3}' || true
)"

# Fallback: se por algum motivo não existir "dialout" no host, tenta pegar o GID direto do device (se existir)
if [[ -z "${DIALOUT_GID}" ]]; then
  if [[ -e /dev/ttyACM0 ]]; then
    DIALOUT_GID="$(stat -c '%g' /dev/ttyACM0)"
  elif compgen -G "/dev/ttyUSB*" >/dev/null; then
    DIALOUT_GID="$(stat -c '%g' /dev/ttyUSB0 2>/dev/null || true)"
  fi
fi

if [[ -z "${DIALOUT_GID}" ]]; then
  echo "ERROR: não consegui detectar o GID do grupo (dialout) do host."
  echo "Conecte a placa e confira no host: ls -l /dev/ttyACM* /dev/ttyUSB*"
  exit 1
fi

mkdir -p \
  "${HOME}/.cache/vscode-server-zephyr" \
  "${HOME}/.cache/vscode-config-zephyr" \
  "${HOME}/.cache/vscode-config-zephyr-oss" \
  "${HOME}/.cache/vscode-config-zephyr-insiders" \
  "${HOME}/.cache/vscode-cpptools-zephyr"

docker run --rm -it \
  --init \
  --privileged \
  -v /dev:/dev \
  --user "$(id -u):$(id -g)" \
  --group-add "${DIALOUT_GID}" \
  -e HOME=/home/dev \
  -e CCACHE_DIR=/ccache \
  -e CCACHE_MAXSIZE=10G \
  -v "${WS}:/work" \
  -v "${HOME}/.cache/zephyr-ccache:/ccache" \
  -v "${HOME}/.cache/pip:/home/dev/.cache/pip" \
  -v "${HOME}/.cache/vscode-server-zephyr:/home/dev/.vscode-server" \
  -v "${HOME}/.cache/vscode-config-zephyr:/home/dev/.config/Code" \
  -v "${HOME}/.cache/vscode-config-zephyr-oss:/home/dev/.config/Code - OSS" \
  -v "${HOME}/.cache/vscode-config-zephyr-insiders:/home/dev/.config/Code - Insiders" \
  -v "${HOME}/.cache/vscode-cpptools-zephyr:/home/dev/.cache/ms-vscode-cpptools" \
  --workdir /work \
  "${IMAGE}" \
  bash -lc '
set -euo pipefail

# Garantir HOME funcional mesmo que /home/dev não exista na imagem
if [ ! -d "${HOME}" ]; then
  export HOME="/tmp/devhome"
fi
mkdir -p "${HOME}"

bootstrap() {
  echo ">>> First run bootstrap..."

  # west init se ainda não existe workspace
  if [ ! -d .west ]; then
    west init -l /work/manifest
    west update
    west zephyr-export
  fi

  python3 -m venv .venv
  source .venv/bin/activate

  python -m pip install -U pip wheel
  python -m pip install -U west
  python -m pip install -r zephyr/scripts/requirements.txt
  west packages pip --install

  echo ">>> Bootstrap done"
}

mkdir -p "${HOME}/.cache/pip"

if [ ! -d .venv ]; then
  bootstrap
else
  source .venv/bin/activate
fi

echo ">>> Zephyr dev env ready"
echo ">>> id: $(id)"
echo ">>> serial devices:"
shopt -s nullglob
devs=(/dev/ttyACM* /dev/ttyUSB*)
if (( ${#devs[@]} )); then
  ls -l "${devs[@]}" 2>/dev/null || true
else
  echo "  (none)"
fi
exec bash
'