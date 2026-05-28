#!/usr/bin/env bash
set -euo pipefail

if [ ! -f .env ]; then
  echo "Erro: arquivo .env não encontrado. Copie .env.example para .env e preencha os valores."
  exit 1
fi
set -a; source .env; set +a

IMAGE_TAG="${1:-latest}"
FULL_IMAGE="${DOCKERHUB_USER}/${DOCKERHUB_REPO}:${IMAGE_TAG}"

echo "==> Build da imagem (linux/amd64)..."
docker build --platform linux/amd64 -t "${FULL_IMAGE}" .

echo "==> Push para Docker Hub: ${FULL_IMAGE}..."
docker push "${FULL_IMAGE}"

echo ""
echo "Imagem disponível em: https://hub.docker.com/r/${DOCKERHUB_USER}/${DOCKERHUB_REPO}"
echo ""
echo "Para subir a stack com a imagem do registry:"
echo "  docker compose up -d"
