# Canary Deployment Demo (Ingress → Istio → Progressive Traffic)

This repository contains a minimal FastAPI app and Kubernetes/Istio manifests that implement a progressive canary rollout: traffic flows through an Ingress Gateway into Istio, then gradually shifts from version `v1` to `v2` (10% → 50% → 100%). Prometheus and Grafana are assumed to be present to observe metrics during the rollout.

## Repository Layout

```
.
├── app/fastapi-demo           # FastAPI reference service + Dockerfile
├── infra/terraform            # AWS VPC + EKS provisioning
├── k8s                        # Namespace, Deployments, Service
├── manifests/istio            # Gateway, VirtualService, DestinationRule
└── scripts                    # Utility helpers (deploy + AWS image build)
```

## FastAPI Demo Service

- `main.py` exposes `/healthz` and `/greet`.
- `APP_VERSION` defines which version string is returned; deployments set it to `v1` or `v2`.
- Build locally and push to your registry (replace the `ghcr.io/example` placeholder).

```bash
cd /home/champ/site/project-3/app/fastapi-demo
docker build -t ghcr.io/<org>/canary-demo:v1 .
# Update APP_VERSION env, make changes, rebuild for v2
docker push ghcr.io/<org>/canary-demo:v1
docker push ghcr.io/<org>/canary-demo:v2
```

## AWS Prerequisites

- AWS account with IAM permissions to create VPC, IAM roles, EKS, ECR, and CloudWatch resources.
- `aws` CLI configured (`aws configure sso|configure`).
- `terraform >= 1.6`, `kubectl`, `helm`, `istioctl`, and Docker.
- Route 53 (or any DNS manager) entry you can point at the Istio ingress ELB; interim testing can rely on `/etc/hosts`.
- (Optional) Amazon Managed Prometheus/Grafana, but Istio demo install already deploys Prometheus/Grafana pods into the cluster.

## Provision AWS Infrastructure (Terraform)

```bash
cd /home/champ/site/project-3/infra/terraform
terraform init
terraform apply -auto-approve \
  -var aws_region=us-east-1 \
  -var cluster_name=canary-demo-eks \
  -var environment=dev
```

Outputs include the cluster name and region. When the apply finishes, generate kubeconfig credentials:

```bash
aws eks update-kubeconfig --name canary-demo-eks --region us-east-1
```

> The Terraform module creates:
> - Dedicated VPC (public/private subnets, NAT gateway, routing)
> - EKS control plane + managed node group (t3.large by default)
> - IAM roles for the cluster and worker nodes (IRSA enabled)

## Install Istio + Observability on EKS

```bash
istioctl install --set profile=demo -y
kubectl label namespace canary-demo istio-injection=enabled --overwrite || true
```

The demo profile ships Prometheus, Grafana, Kiali, and Jaeger. Confirm the ingress gateway is up:

```bash
kubectl -n istio-system get svc istio-ingressgateway
```

Note the ELB hostname and map `canary.demo.local` to it (Route 53 A/ALIAS record or local `/etc/hosts` entry).

## Build + Push Images to Amazon ECR

```bash
cd /home/champ/site/project-3
AWS_REGION=us-east-1 ECR_REPO=canary-demo ./scripts/aws-build-push.sh
```

The script:

- Creates an ECR repo if needed
- Builds two images (`v1`, `v2`) using the FastAPI source
- Pushes them to `ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/canary-demo`

Copy the emitted URI into `k8s/deployment-v1.yaml` and `k8s/deployment-v2.yaml` (placeholders are already in place).

## Deploy the Baseline

```bash
cd /home/champ/site/project-3
./scripts/deploy.sh
```

This creates namespace `canary-demo`, both deployments, the cluster `Service`, the Istio `Gateway`, and a `VirtualService` that routes 90% to `v1`, 10% to `v2`.

Hit the ingress endpoint (ELB DNS or Route 53 record):

```bash
curl -H "Host: canary.demo.local" http://<ingress-elb-dns>/greet
```

Expect responses alternating between `v1` and `v2` according to the virtual service weights.

## Progressive Traffic Shifting

1. **Initial canary (10%)** – already defined in `manifests/istio/virtualservice-destinationrule.yaml`.
2. **Mid rollout (50%)**:
   ```bash
   kubectl -n canary-demo patch virtualservice canary-demo \
     --type='merge' \
     -p '{"spec":{"http":[{"route":[{"destination":{"host":"canary-demo.canary-demo.svc.cluster.local","subset":"v1"},"weight":50},{"destination":{"host":"canary-demo.canary-demo.svc.cluster.local","subset":"v2"},"weight":50}]}]}}'
   ```
3. **Full rollout (100%)**:
   ```bash
   kubectl -n canary-demo patch virtualservice canary-demo \
     --type='merge' \
     -p '{"spec":{"http":[{"route":[{"destination":{"host":"canary-demo.canary-demo.svc.cluster.local","subset":"v1"},"weight":0},{"destination":{"host":"canary-demo.canary-demo.svc.cluster.local","subset":"v2"},"weight":100}]}]}}'
   ```
4. **Clean-up** – once satisfied, remove `v1` deployment or repurpose it for the next release.

## Monitoring with Prometheus & Grafana

- **Metrics**: Query `istio_requests_total{destination_workload="canary-demo-v2"}` to watch error rates/latency shifts. 
- **Dashboards**: Grafana `Istio Service Dashboard` shows success rate, p95 latency, request volume per subset. Observe for each stage before proceeding.
- **Alerts**: Configure simple Prometheus rule for error-rate spike during canary (example):

```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: canary-demo
  namespace: canary-demo
spec:
  groups:
    - name: canary.alerts
      rules:
        - alert: CanaryErrorBudgetBurn
          expr: rate(istio_requests_total{reporter="destination", response_code!~"2..", destination_workload="canary-demo-v2"}[5m]) 
                / rate(istio_requests_total{reporter="destination", destination_workload="canary-demo-v2"}[5m]) > 0.05
          for: 5m
          labels:
            severity: critical
          annotations:
            summary: "v2 exceeds 5% error rate"
```

## Optional: Automate Weight Changes

- Use `kubectl apply -f manifests/istio/virtualservice-destinationrule.yaml` after editing weights and committing.
- Integrate with Argo Rollouts or Flagger for automatic promotion once SLOs pass.
- Add `/greet` synthetic checks via `k6`, `locust`, or `hey` to simulate user traffic during the canary.

## Cleanup

```bash
kubectl delete ns canary-demo
cd /home/champ/site/project-3/infra/terraform
terraform destroy
```

The namespace deletion removes in-cluster components, while the Terraform destroy removes EKS, node groups, VPC, and IAM resources.

