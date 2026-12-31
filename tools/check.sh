#!/usr/bin/env bash
# Lint (selene), format (stylua --check) et typecheck (luau-lsp) du dossier src/, puis tests unitaires (Lune).
# Usage : bash tools/check.sh [--fix]   (--fix applique le formatage StyLua)
set -u
cd "$(dirname "$0")/.."
export PATH="$HOME/.rokit/bin:$PATH"

# Définitions de types alignées sur la version de luau-lsp déclarée dans rokit.toml
LSP_VERSION=$(sed -n 's/^luau-lsp *= *"[^@]*@\([0-9.]*\)".*/\1/p' rokit.toml)
DEFS="tools/globalTypes-$LSP_VERSION.d.luau"
if [ ! -f "$DEFS" ]; then
	curl -sSfL -o "$DEFS" "https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/$LSP_VERSION/scripts/globalTypes.d.luau" || exit 1
fi
rojo sourcemap default.project.json -o sourcemap.json >/dev/null

status=0
echo "== selene"
selene --display-style quiet src || status=1

echo "== stylua"
if [ "${1:-}" = "--fix" ]; then
	stylua src tests
else
	stylua --check src tests >/dev/null 2>&1 && echo "ok" || { echo "fichiers non formatés (bash tools/check.sh --fix)"; status=1; }
fi

echo "== luau-lsp"
luau-lsp analyze --sourcemap=sourcemap.json --definitions="$DEFS" --base-luaurc=.luaurc src || status=1

echo "== docs"
# Un numéro de ligne se périme à chaque PR : les docs citent la fonction ou le bloc, pas fichier.luau:ligne
if grep -rnE '\.luau:[0-9]' docs CLAUDE.md --include='*.md'; then
	echo "docs : citer la fonction, pas le numéro de ligne (références ci-dessus)"
	status=1
else
	echo "ok"
fi

echo "== binaires"
# Une branche d'avant la sortie de Git LFS peut ramener un pointeur (3 lignes de texte) à la place du vrai fichier
pointers=$(git grep -l "^version https://git-lfs.github.com/spec/" -- assets)
if [ -n "$pointers" ]; then
	echo "$pointers"
	echo "pointeurs Git LFS ci-dessus, pour chacun : git lfs smudge < fichier > fichier.tmp && mv fichier.tmp fichier, puis git add"
	status=1
else
	echo "ok"
fi

echo "== tests"
lune run tests/run.luau || status=1

exit $status
