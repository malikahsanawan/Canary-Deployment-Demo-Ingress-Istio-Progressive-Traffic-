#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="${ROOT_DIR}/app/fastapi-demo"

AWS_REGION="${AWS_REGION:-us-east-1}"
ECR_REPO="${ECR_REPO:-canary-demo}"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
ECR_REGISTRY="${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
IMAGE_BASE="${ECR_REGISTRY}/${ECR_REPO}"

echo "Ensuring ECR repository ${ECR_REPO} exists in ${AWS_REGION}..."
aws ecr describe-repositories --repository-names "${ECR_REPO}" --region "${AWS_REGION}" >/dev/null 2>&1 || \
  aws ecr create-repository --repository-name "${ECR_REPO}" --image-scanning-configuration scanOnPush=true --region "${AWS_REGION}"

echo "Logging into ${ECR_REGISTRY}..."
aws ecr get-login-password --region "${AWS_REGION}" | docker login --username AWS --password-stdin "${ECR_REGISTRY}"

echo "Building v1..."
docker build --build-arg APP_VERSION=v1 -t "${IMAGE_BASE}:v1" "${APP_DIR}"

echo "Building v2..."
docker build --build-arg APP_VERSION=v2 -t "${IMAGE_BASE}:v2" "${APP_DIR}"

echo "Pushing images..."
docker push "${IMAGE_BASE}:v1"
docker push "${IMAGE_BASE}:v2"

cat <<EOF

Images available:
  ${IMAGE_BASE}:v1
  ${IMAGE_BASE}:v2

Update k8s/deployment-v1.yaml and deployment-v2.yaml with these URIs.
EOF

