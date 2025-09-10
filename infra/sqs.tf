resource "aws_sqs_queue" "create_request_card_sqs" {
  name = "create-request-card-sqs"
}

resource "aws_sqs_queue" "create_request_card_dlq" {
  name = "error-create-request-card-sqs"
}
