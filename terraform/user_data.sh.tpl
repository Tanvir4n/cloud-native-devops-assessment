#!/bin/bash
set -euo pipefail

dnf update -y
dnf install -y docker awscli

systemctl enable docker
systemctl start docker

# Authenticate to ECR and start container if the initial tag exists
ECR_REGISTRY="${ecr_repo_url%%/*}"
if aws ecr get-login-password --region "${aws_region}" | docker login --username AWS --password-stdin "$ECR_REGISTRY"; then
  if docker pull "${ecr_repo_url}:${app_image_tag}"; then
    docker run -d \
      --name devops-app \
      --restart unless-stopped \
      -p "${app_port}:${app_port}" \
      -e "PORT=${app_port}" \
      -e "ENVIRONMENT=${environment}" \
      -e "APP_VERSION=${app_image_tag}" \
      --log-driver=awslogs \
      --log-opt "awslogs-group=${log_group_name}" \
      --log-opt "awslogs-region=${aws_region}" \
      --log-opt "awslogs-stream=devops-app" \
      "${ecr_repo_url}:${app_image_tag}"
  fi
fi
