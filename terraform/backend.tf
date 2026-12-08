# Remote state stored in S3 with DynamoDB state locking.
# Initialize with:
#   terraform init -backend-config="bucket=<YOUR_STATE_BUCKET>" \
#                  -backend-config="key=devops-assessment/${var.environment}/terraform.tfstate" \
#                  -backend-config="region=us-east-1" \
#                  -backend-config="dynamodb_table=<YOUR_LOCK_TABLE>"
terraform {
  backend "s3" {
    encrypt = true
  }
}
