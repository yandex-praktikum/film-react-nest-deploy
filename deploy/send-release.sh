#!/usr/bin/env bash
set -euo pipefail
umask 077

port=${DEPLOY_PORT:-22}
slot="${RELEASE_TAG}-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}"
if [[ ! "$slot" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-[0-9]+-[0-9]+$ ||
      ! "$DEPLOY_HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ||
      ! "$DEPLOY_USER" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ||
      ! "$DEPLOY_PATH" =~ ^(/[a-zA-Z0-9_-]+)+$ ||
      ! "$port" =~ ^[1-9][0-9]{0,4}$ ||
      ! "$FILM_DOMAIN" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]+$ ||
      ! "$BACKEND_IMAGE" =~ ^ghcr\.io/[a-z0-9_.-]+/[a-z0-9_.-]+-backend@sha256:[0-9a-f]{64}$ ||
      ! "$FRONTEND_IMAGE" =~ ^ghcr\.io/[a-z0-9_.-]+/[a-z0-9_.-]+-frontend@sha256:[0-9a-f]{64}$ ]]; then
  echo 'Проверьте параметры релиза, домена, SSH и имена образов.' >&2
  exit 2
fi
(( port <= 65535 ))

work=$(mktemp -d)
staging=''
rollback=0
host="$DEPLOY_USER@$DEPLOY_HOST"
printf '%s\n' "$DEPLOY_SSH_KEY" > "$work/key"
printf '%s\n' "$DEPLOY_HOST_KEY" > "$work/known_hosts"
ssh_options=(-F /dev/null -i "$work/key" -o "Port=$port" -o BatchMode=yes -o IdentitiesOnly=yes
  -o "UserKnownHostsFile=$work/known_hosts" -o GlobalKnownHostsFile=/dev/null
  -o StrictHostKeyChecking=yes -o ConnectTimeout=10 -o ServerAliveInterval=20 -o ServerAliveCountMax=3)

remote() { ssh "${ssh_options[@]}" "$host" "$1"; }

cleanup() {
  if (( rollback )); then
    remote "bash '$staging/apply-release.sh' rollback '$DEPLOY_PATH' '$slot'" ||
      echo 'Не удалось автоматически восстановить предыдущий релиз.' >&2
  fi
  if [[ -n "$staging" ]]; then
    remote "rm -f -- '$staging/film.tar.gz' '$staging/apply-release.sh' && rmdir -- '$staging'" ||
      echo 'Не удалось убрать временный архив на ВМ.' >&2
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT

# Берём только файлы Compose и исходные SQL. Файл .env остаётся на ВМ.
tar -czf "$work/film.tar.gz" \
  deploy/compose.yml deploy/compose.caddy.yml deploy/Caddyfile deploy/postgres-init.sh deploy/verify.mjs \
  backend/test/prac.init.sql backend/test/prac.films.sql backend/test/prac.shedules.sql
upload_directory=$(remote "umask 077; mktemp -d '$DEPLOY_PATH/.upload.XXXXXXXX'")
[[ "$upload_directory" == "$DEPLOY_PATH"/.upload.???????? && "$upload_directory" =~ ^/[a-zA-Z0-9_/.-]+$ ]]
staging=$upload_directory
scp "${ssh_options[@]}" "$work/film.tar.gz" deploy/apply-release.sh "$host:$staging/"

rollback=1
remote "bash '$staging/apply-release.sh' prepare '$DEPLOY_PATH' '$slot' '$staging/film.tar.gz' '$BACKEND_IMAGE' '$FRONTEND_IMAGE' '$FILM_DOMAIN'"
node deploy/verify.mjs --asset --attempts 12 "https://$FILM_DOMAIN"
remote "bash '$staging/apply-release.sh' confirm '$DEPLOY_PATH' '$slot'"
rollback=0
