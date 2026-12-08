#!/usr/bin/env bash
set -euo pipefail
umask 077

operation=$1
root=$2
slot=$3
[[ "$root" =~ ^(/[a-zA-Z0-9_-]+)+$ && -r "$root/.env" ]]
[[ "$slot" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-[0-9]+-[0-9]+$ ]]
release="releases/$slot"

exec 9>"$root/.release.lock"
flock -w 300 9

for marker in current .pending; do
  if [[ -L "$root/$marker" ]]; then
    target=$(readlink "$root/$marker")
    [[ "$target" =~ ^releases/v[0-9]+\.[0-9]+\.[0-9]+-[0-9]+-[0-9]+$ && -d "$root/$target" ]] || {
      printf 'Неизвестный указатель релиза: %s\n' "$marker" >&2
      exit 1
    }
  elif [[ -e "$root/$marker" ]]; then
    printf 'Имя %s зарезервировано для указателя релиза.\n' "$marker" >&2
    exit 1
  fi
done

compose_at() {
  local directory="$root/$1"
  shift
  docker compose --project-name film --env-file "$root/.env" \
    --env-file "$directory/.images.env" \
    -f "$directory/deploy/compose.yml" -f "$directory/deploy/compose.caddy.yml" "$@"
}

activate() {
  # Существующий PostgreSQL продолжает работать с тем же томом.
  compose_at "$1" up -d --no-recreate --wait --wait-timeout 90 postgres &&
    compose_at "$1" up -d --no-deps --wait --wait-timeout 90 backend frontend caddy &&
    compose_at "$1" exec -T backend node /app/verify.mjs --internal --asset http://127.0.0.1:3000
}

current_release() {
  if [[ -L "$root/current" ]]; then readlink "$root/current"; fi
}

pending_release() {
  if [[ -L "$root/.pending" ]]; then readlink "$root/.pending"; fi
}

rollback_pending() {
  local pending previous
  pending=$(pending_release)
  [[ -n "$pending" && "$pending" == "$1" ]] || return 0

  previous=$(current_release)
  if [[ "$previous" == "$pending" ]]; then
    # Подтверждение уже записано, если прервались на уборке.
    rm -- "$root/.pending"
  elif [[ -n "$previous" ]]; then
    printf 'Восстанавливаем %s\n' "$previous"
    activate "$previous" && rm -- "$root/.pending"
  else
    echo 'Подтверждённого релиза пока нет. Останавливаем приложение кандидата.'
    compose_at "$pending" stop backend frontend caddy && rm -- "$root/.pending"
  fi
}

case "$operation" in
  prepare)
    archive=$4
    backend=$5
    frontend=$6
    domain=$7
    [[ "$archive" == "$root"/.upload.????????/film.tar.gz && -f "$archive" ]]
    [[ "$backend" =~ ^ghcr\.io/[a-z0-9_.-]+/[a-z0-9_.-]+-backend@sha256:[0-9a-f]{64}$ ]]
    [[ "$frontend" =~ ^ghcr\.io/[a-z0-9_.-]+/[a-z0-9_.-]+-frontend@sha256:[0-9a-f]{64}$ ]]

    pending=$(pending_release)
    if [[ -n "$pending" ]]; then rollback_pending "$pending"; fi
    mkdir -p -- "$root/releases"
    [[ ! -e "$root/$release" ]]
    scratch=$(mktemp -d "$root/.candidate.XXXXXXXX")
    trap 'rm -rf -- "$scratch"' EXIT
    tar -xzf "$archive" -C "$scratch" --no-same-owner --no-same-permissions
    # Эти файлы монтируются в контейнеры, где команда выполняется от другого UID.
    chmod 755 "$scratch/deploy/postgres-init.sh" "$scratch/backend/test"
    chmod 644 "$scratch/deploy/Caddyfile" "$scratch/deploy/verify.mjs" "$scratch/backend/test/"*.sql
    printf 'BACKEND_IMAGE=%s\nFRONTEND_IMAGE=%s\n' "$backend" "$frontend" > "$scratch/.images.env"
    mv -- "$scratch" "$root/$release"

    compose_at "$release" config --quiet
    actual_domain=$(compose_at "$release" config --environment | sed -n 's/^FILM_DOMAIN=//p')
    if [[ "$actual_domain" != "$domain" ]]; then
      echo 'FILM_DOMAIN на ВМ должен совпадать с переменной GitHub Actions.' >&2
      exit 1
    fi
    compose_at "$release" pull backend frontend
    ln -s -- "$release" "$root/.pending"
    if ! activate "$release"; then
      rollback_pending "$release" || echo 'Восстановление не удалось, кандидат сохранён для повторной диагностики.' >&2
      exit 1
    fi
    ;;
  confirm)
    if [[ "$(current_release)" != "$release" ]]; then
      [[ "$(pending_release)" == "$release" ]]
      marker=$(mktemp -d "$root/.confirm.XXXXXXXX")
      trap 'rm -rf -- "$marker"' EXIT
      ln -s -- "$release" "$marker/current"
      mv -Tf -- "$marker/current" "$root/current"
    fi
    if [[ "$(pending_release)" == "$release" ]]; then rm -- "$root/.pending"; fi
    printf 'Подтверждён релиз %s\n' "$slot"
    ;;
  rollback)
    rollback_pending "$release"
    ;;
  *)
    echo 'Ожидается prepare, confirm или rollback.' >&2
    exit 2
    ;;
esac
