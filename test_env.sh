#!/usr/bin/env bash
#
# test_env.sh : lance check_env.sh sur l'instance IRIS, soit dans un conteneur Docker
# (service "iris" du docker-compose.yml de ce dépôt, données durables dans /iris-data),
# soit sur l'hôte local. Lecture seule, ne gèle pas IRIS.
#
# Usage : ./test_env.sh                      (pose les questions)
#         CONTAINER=<nom> ./test_env.sh      (conteneur imposé, sans question)
#         CONTAINER=none IRIS_HOME=/iris ./test_env.sh   (hôte local)

set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Conteneur Docker ---------------------------------------------------------
# Conteneur du service "iris" de CE dépôt (projet docker compose de ce répertoire) :
# on n'utilise pas "docker ps" global, qui verrait les conteneurs des autres dépôts.
repo_container() {
  command -v docker >/dev/null 2>&1 || return 0
  local id
  id="$(docker compose -f "$DIR/docker-compose.yml" ps --status running -q iris 2>/dev/null | head -1)"
  [[ -n "$id" ]] && docker inspect -f '{{.Name}}' "$id" 2>/dev/null | sed 's|^/||'
  return 0
}

if [[ -z "${CONTAINER:-}" ]]; then
  DEFAULT_C="$(repo_container)"; DEFAULT_C="${DEFAULT_C:-none}"
  read -r -p "Conteneur Docker IRIS ('none' = hôte local) [$DEFAULT_C] : " ANSWER
  CONTAINER="${ANSWER:-$DEFAULT_C}"
fi

if [[ "$CONTAINER" != none ]]; then
  command -v docker >/dev/null 2>&1 || { echo "Erreur : docker introuvable." >&2; exit 1; }
  if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    echo "Erreur : le conteneur '$CONTAINER' n'est pas démarré (docker ps)." >&2
    echo "Astuce : docker compose up -d iris, ou CONTAINER=none pour l'hôte local." >&2
    exit 1
  fi
  # Répertoire durable (ISC_DATA_DIRECTORY) sinon répertoire d'installation
  DATA_DIR="$(docker exec "$CONTAINER" printenv ISC_DATA_DIRECTORY 2>/dev/null | tr -d '\r')"
  INSTALL_DIR="$(docker exec "$CONTAINER" printenv ISC_PACKAGE_INSTALLDIR 2>/dev/null | tr -d '\r')"
  INSTALL_DIR="${INSTALL_DIR:-/usr/irissys}"
  CPF_DIR="${DATA_DIR:-$INSTALL_DIR}"; CPF_DIR="${CPF_DIR%/}"
  if ! docker exec "$CONTAINER" test -r "$CPF_DIR/iris.cpf"; then
    echo "Erreur : $CPF_DIR/iris.cpf introuvable dans le conteneur $CONTAINER." >&2
    exit 1
  fi
  echo "Conteneur=$CONTAINER  iris.cpf=$CPF_DIR/iris.cpf  IRIS_HOME=$INSTALL_DIR"
  # check_env.sh est transmis sur l'entrée standard : rien à installer dans le conteneur
  exec docker exec -i \
    -e IRIS_HOME="$INSTALL_DIR" -e IRIS_IN_CONTAINER=1 -e BACKUP_MOUNT="${BACKUP_MOUNT-/backup}" \
    "$CONTAINER" bash -s -- "$CPF_DIR/iris.cpf" < "$DIR/check_env.sh"
fi

# --- Hôte local ---------------------------------------------------------------
DEFAULT="${IRIS_HOME:-/usr/irissys}"
read -r -p "IRIS_HOME (répertoire d'installation d'IRIS) [$DEFAULT] : " ANSWER
IRIS_HOME="${ANSWER:-$DEFAULT}"
IRIS_HOME="${IRIS_HOME%/}"

if [[ ! -r "$IRIS_HOME/iris.cpf" ]]; then
  echo "Erreur : $IRIS_HOME/iris.cpf introuvable ou illisible." >&2
  echo "Astuce : 'iris list' affiche le répertoire d'installation (directory) de chaque instance." >&2
  exit 1
fi

echo "IRIS_HOME=$IRIS_HOME"
export IRIS_HOME IRIS_IN_CONTAINER=0
exec "$DIR/check_env.sh" "$IRIS_HOME/iris.cpf"
