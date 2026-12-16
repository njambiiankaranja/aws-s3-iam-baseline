variable "region" {
  description = "AWS region to build in"
  type        = string
  default     = "us-east-1"
}
variable "project_name" {
  description = "Name prefix for resources"
  type        = string
  default     = "aws-s3-iam-baseline"
}