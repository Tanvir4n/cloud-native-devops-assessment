output "instance_id" {
  description = "EC2 instance ID (used by CD pipeline for SSM deployments)"
  value       = aws_instance.app.id
}

output "public_ip" {
  description = "Public IP address of the EC2 instance"
  value       = aws_instance.app.public_ip
}

output "app_url" {
  description = "HTTP endpoint of the deployed application"
  value       = "http://${aws_instance.app.public_ip}:${var.app_port}"
}

output "ecr_repository_url" {
  description = "ECR repository URL for pushing application images"
  value       = aws_ecr_repository.app.repository_url
}

output "cloudwatch_log_group" {
  description = "CloudWatch Log Group receiving container logs"
  value       = aws_cloudwatch_log_group.app.name
}
