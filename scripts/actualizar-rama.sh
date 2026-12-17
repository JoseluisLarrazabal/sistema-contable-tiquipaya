#!/usr/bin/env bash
# Actualiza la rama actual con origin/main guardando antes los cambios sin commitear.
# Uso: bash scripts/actualizar-rama.sh
set -euo pipefail

echo "Rama actual: $(git branch --show-current)"
git fetch origin

STASHED=0
if ! git diff --quiet || ! git diff --cached --quiet || [ -n "$(git ls-files --others --exclude-standard)" ]; then
  echo "Guardando cambios locales (incluidos archivos nuevos) en stash..."
  git stash push -u -m "actualizar-rama-$(date +%Y%m%d-%H%M%S)" >/dev/null
  STASHED=1
fi

git rebase origin/main

if [ "$STASHED" -eq 1 ]; then
  echo "Restaurando cambios locales..."
  git stash pop
fi

echo "Rama actualizada. Revisa 'git status' y 'git log --oneline -5'."
