data "aws_iam_policy_document" "assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
}

# Reader: list the bucket and download objects
resource "aws_iam_role" "reader" {
  name               = "${var.project_name}-reader"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
}

data "aws_iam_policy_document" "reader" {
  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.main.arn]
  }

  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.main.arn}/*"]
  }
}

resource "aws_iam_role_policy" "reader" {
  name   = "read-bucket"
  role   = aws_iam_role.reader.id
  policy = data.aws_iam_policy_document.reader.json
}

# Writer: upload objects only
resource "aws_iam_role" "writer" {
  name               = "${var.project_name}-writer"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
}

data "aws_iam_policy_document" "writer" {
  statement {
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.main.arn}/*"]
  }
}

resource "aws_iam_role_policy" "writer" {
  name   = "write-bucket"
  role   = aws_iam_role.writer.id
  policy = data.aws_iam_policy_document.writer.json
}