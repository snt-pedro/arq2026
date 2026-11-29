#!/usr/bin/env bash
# Valida o docs/c4/workspace.dsl e gera um PNG por visão em docs/c4/img/.
# Precisa só do Docker. Rode de novo sempre que o workspace.dsl mudar.
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
C4="$RAIZ/docs/c4"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cp "$C4/workspace.dsl" "$TMP/"

echo "Validando o workspace.dsl..."
docker run --rm -v "$TMP":/w structurizr/structurizr \
    validate -workspace /w/workspace.dsl

echo "Exportando as visões para C4-PlantUML..."
docker run --rm -v "$TMP":/w structurizr/structurizr \
    export -workspace /w/workspace.dsl -format plantuml/c4plantuml -output /w/puml

echo "Gerando os PNGs..."
docker run --rm -v "$TMP/puml":/data plantuml/plantuml \
    -tpng -charset UTF-8 '/data/*.puml'

mkdir -p "$C4/img"
rm -f "$C4"/img/*.png
for png in "$TMP"/puml/structurizr-*.png; do
    nome="$(basename "$png")"
    cp "$png" "$C4/img/${nome#structurizr-}"
done

echo "Pronto: $(find "$C4/img" -name '*.png' | wc -l | tr -d ' ') diagramas em docs/c4/img/"
