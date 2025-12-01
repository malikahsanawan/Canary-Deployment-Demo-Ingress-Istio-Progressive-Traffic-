#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

kubectl apply -f "${ROOT_DIR}/k8s/namespace.yaml"
kubectl apply -f "${ROOT_DIR}/k8s/deployment-v1.yaml"
kubectl apply -f "${ROOT_DIR}/k8s/deployment-v2.yaml"
kubectl apply -f "${ROOT_DIR}/k8s/service.yaml"
kubectl apply -f "${ROOT_DIR}/manifests/istio/gateway.yaml"
kubectl apply -f "${ROOT_DIR}/manifests/istio/virtualservice-destinationrule.yaml"

