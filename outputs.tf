output "bucket_name" {
  description = "Name of the S3 bucket"
  value       = aws_s3_bucket.main.id
}
output "reader_role_arn" {
  value = aws_iam_role.reader.arn
}

output "writer_role_arn" {
  value = aws_iam_role.writer.arn
}