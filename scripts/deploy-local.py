#!/usr/bin/env python3
"""Kompletter lokaler Deploy nach Minikube – dieselben Schritte wie der Deploy-Job der Pipeline.

1. Vorabcheck   2. Tests   3. Namespace   4. Datenbank-Secret   5. ConfigMap + MariaDB
6. Image in Minikube bauen   7. Service, PDB, Deployment   8. warten   9. Smoke-Test
"""

from datetime import datetime

from kurslib import PROJECT_DIR, env, minikube_ip, run

PROFILE = env("MINIKUBE_PROFILE", "minikube")
NAMESPACE = env("K8S_NAMESPACE", "training")
IMAGE_NAME = env("IMAGE_NAME", "task-api")
IMAGE_TAG = env("IMAGE_TAG", f"manual-{datetime.now():%Y%m%d%H%M%S}")
IMAGE = f"{IMAGE_NAME}:{IMAGE_TAG}"
KUBECTL = ("kubectl", "--namespace", NAMESPACE)
CHILD_ENV = {"K8S_NAMESPACE": NAMESPACE, "IMAGE_NAME": IMAGE_NAME, "MINIKUBE_PROFILE": PROFILE}

run("./scripts/preflight.py")
run("uv", "run", "pytest", "-q")
run("kubectl", "apply", "--filename", "k8s/namespace.yaml")
run("./scripts/ensure-database-secret.py", extra_env=CHILD_ENV)

run(*KUBECTL, "apply", "--filename", "k8s/configmap.yaml")
run(*KUBECTL, "apply", "--filename", "k8s/mariadb-service.yaml")
run(*KUBECTL, "apply", "--filename", "k8s/mariadb-statefulset.yaml")
run(*KUBECTL, "rollout", "status", "statefulset/mariadb", "--timeout=300s")

run("minikube", "image", "build", "--profile", PROFILE, "--tag", IMAGE, ".")

run(*KUBECTL, "apply", "--filename", "k8s/service.yaml")
run(*KUBECTL, "apply", "--filename", "k8s/pod-disruption-budget.yaml")
deployment = (PROJECT_DIR / "k8s/deployment.yaml").read_text().replace("task-api:IMAGE_TAG", IMAGE)
run(*KUBECTL, "apply", "--filename", "-", input_text=deployment)
run(*KUBECTL, "rollout", "status", "deployment/task-api", "--timeout=300s")

base_url = f"http://{minikube_ip(PROFILE)}:30081"
run("./scripts/smoke-test.py", extra_env={**CHILD_ENV, "BASE_URL": base_url})
print(f"API:   {base_url}/api/health")
print(f"Image: {IMAGE}")
