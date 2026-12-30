# The query Lambda — the Gateway target. It talks to Aurora over the Data API, so
# it needs rds-data + read access to the RDS-managed secret. No VPC config.

data "archive_file" "db_query" {
  type        = "zip"
  source_file = "${path.module}/../lambda_src/db_query.py"
  output_path = "${path.module}/.build/db_query.zip"
}

resource "aws_iam_role" "lambda" {
  name = "${var.name_prefix}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_basic" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda_data_api" {
  name = "rds-data-access"
  role = aws_iam_role.lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["rds-data:ExecuteStatement", "rds-data:BatchExecuteStatement"]
        Resource = module.db.cluster_arn
      },
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = module.db.secret_arn
      },
    ]
  })
}

resource "aws_lambda_function" "db_query" {
  function_name    = "${var.name_prefix}-db-query"
  role             = aws_iam_role.lambda.arn
  handler          = "db_query.lambda_handler"
  runtime          = "python3.12"
  timeout          = 30
  filename         = data.archive_file.db_query.output_path
  source_code_hash = data.archive_file.db_query.output_base64sha256

  environment {
    variables = {
      CLUSTER_ARN = module.db.cluster_arn
      SECRET_ARN  = module.db.secret_arn
      DB_NAME     = module.db.database_name
    }
  }
}
