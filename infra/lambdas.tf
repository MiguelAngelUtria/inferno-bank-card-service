resource "aws_iam_role" "lambda_exec_role" {
  name = "lambda-card-service-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action    = "sts:AssumeRole"
        Effect    = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_lambda_function" "create_request_card_lambda" {
  function_name = "create-request-card-lambda"
  runtime       = "nodejs18.x"
  role          = aws_iam_role.lambda_exec_role.arn
  handler       = "index.handler"

  filename         = "${path.module}/../dist/create-request-card.zip"
  source_code_hash = filebase64sha256("${path.module}/../dist/create-request-card.zip")

  environment {
    variables = {
      CARD_TABLE = aws_dynamodb_table.card_table.name
    }
  }
}

resource "aws_lambda_event_source_mapping" "sqs_event" {
  event_source_arn = aws_sqs_queue.create_request_card_sqs.arn
  function_name    = aws_lambda_function.create_request_card_lambda.arn
  batch_size       = 10
}
