# 1. Configuración del proveedor de AWS
provider "aws" {
  region = "us-east-1" # Puedes cambiarla a tu región preferida
}

# Variable para el nombre del proyecto, facilita nombrar recursos
variable "project_name" {
  description = "El nombre del proyecto para prefijar recursos"
  type        = string
  default     = "InfernoBank"
}

# --- RECURSOS PARA EL SERVICIO DE USUARIOS ---

# 2. Base de Datos: Tabla de DynamoDB para los usuarios
resource "aws_dynamodb_table" "user_table" {
  name           = "${var.project_name}-UserTable"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "uuid"
  range_key      = "document"

  attribute {
    name = "uuid"
    type = "S" # S = String
  }

  attribute {
    name = "document"
    type = "S"
  }

  # 👇 1. Añade este nuevo atributo
  attribute {
    name = "email"
    type = "S"
  }

  # 👇 2. Y añade este bloque completo
  global_secondary_index {
    name            = "EmailIndex"
    hash_key        = "email"
    projection_type = "ALL"
  }
}

# 3. Seguridad: Rol y Política de IAM para la Lambda
# Primero, el rol que la Lambda asumirá.
resource "aws_iam_role" "register_user_lambda_role" {
  name = "${var.project_name}-RegisterUserLambdaRole"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{
      Action    = "sts:AssumeRole",
      Effect    = "Allow",
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

# Segundo, la política con los permisos específicos.
resource "aws_iam_policy" "register_user_lambda_policy" {
  name        = "${var.project_name}-RegisterUserLambdaPolicy"
  description = "Permisos para que la lambda de registro escriba en DynamoDB y CloudWatch."

  policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [
      # Permiso para escribir en la tabla de usuarios
      {
        Action   = ["dynamodb:PutItem"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.user_table.arn
      },
      # Permisos para escribir logs
      {
        Action   = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Action   = ["sqs:SendMessage"],
        Effect   = "Allow",
        # Le damos permiso para ambas colas en una lista
        Resource = [ 
          aws_sqs_queue.notification_email_queue.arn,
          aws_sqs_queue.create_request_card_queue.arn
        ]
      }
    ]
  })
}

# Tercero, adjuntar la política al rol.
resource "aws_iam_role_policy_attachment" "lambda_policy_attach" {
  role       = aws_iam_role.register_user_lambda_role.name
  policy_arn = aws_iam_policy.register_user_lambda_policy.arn
}

# 4. Cómputo: Empaquetar el código y crear la Función Lambda
# Empaqueta el código de la lambda en un archivo .zip
data "archive_file" "register_user_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/register-user-lambda"
  output_path = "${path.module}/register-user-lambda.zip"
}

# Creación de la función Lambda
resource "aws_lambda_function" "register_user_lambda" {
  function_name    = "${var.project_name}-RegisterUserLambda"
  filename         = data.archive_file.register_user_lambda_zip.output_path
  source_code_hash = data.archive_file.register_user_lambda_zip.output_base64sha256
  
  handler = "index.handler" # Archivo 'index.js', función 'handler'
  runtime = "nodejs20.x"    # Versión de Node.js
  role    = aws_iam_role.register_user_lambda_role.arn
  timeout = 15 # <--- AÑADE ESTA LÍNEA AQUÍ

   # 👇 Solo tienes que añadir esta parte dentro del bloque existente
  environment {
    variables = {
      TABLE_NAME               = aws_dynamodb_table.user_table.name
      CARD_CREATION_QUEUE_URL  = aws_sqs_queue.create_request_card_queue.url
      NOTIFICATION_QUEUE_URL   = aws_sqs_queue.notification_email_queue.url
    }
  }
}


# 5. Puerta de Entrada: API Gateway para exponer la Lambda
resource "aws_api_gateway_rest_api" "api" {
  name        = "${var.project_name}-API"
  description = "API para Inferno Bank"
}

resource "aws_api_gateway_resource" "register_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_rest_api.api.root_resource_id
  path_part   = "register" # Corresponde a la ruta /register
}

resource "aws_api_gateway_method" "register_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.register_resource.id
  http_method   = "POST"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "lambda_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.register_resource.id
  http_method             = aws_api_gateway_method.register_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.register_user_lambda.invoke_arn
}

# Permiso para que API Gateway invoque la Lambda
resource "aws_lambda_permission" "api_gateway_permission" {
  statement_id  = "AllowAPIGatewayToInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.register_user_lambda.function_name
  principal     = "apigateway.amazonaws.com"

  source_arn = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.register_method.http_method}${aws_api_gateway_resource.register_resource.path}"
}

# Despliegue de la API para que sea accesible
resource "aws_api_gateway_deployment" "api_deployment" {
  rest_api_id = aws_api_gateway_rest_api.api.id

  # Esto hace que se redespliegue si la integración cambia
  # Esto hace que se redespliegue si CUALQUIER integración cambia
  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_integration.lambda_integration.id,
      aws_api_gateway_integration.purchase_integration.id,
      aws_api_gateway_integration.login_integration.id,
      aws_api_gateway_integration.activate_integration.id,
      aws_api_gateway_integration.save_integration.id,
      aws_api_gateway_integration.paid_integration.id,
      aws_api_gateway_integration.get_card_report_integration.id,
      aws_api_gateway_integration.get_profile_integration.id,
      aws_api_gateway_integration.update_profile_integration.id,
      aws_api_gateway_integration.upload_avatar_integration.id,
    ]))
  }


  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "api_stage" {
  deployment_id = aws_api_gateway_deployment.api_deployment.id
  rest_api_id   = aws_api_gateway_rest_api.api.id
  stage_name    = "v1"
}

# --- RECURSOS ADICIONALES PARA USER-SERVICE ---

# 24. Seguridad y Cómputo para la Lambda de obtener perfil
resource "aws_iam_role" "get_profile_lambda_role" {
  name = "${var.project_name}-GetProfileLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{ Action = "sts:AssumeRole", Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

resource "aws_iam_policy" "get_profile_lambda_policy" {
  name = "${var.project_name}-GetProfileLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para LEER de la tabla de usuarios
      {
        Action   = ["dynamodb:Query"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.user_table.arn
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "get_profile_policy_attach" {
  role       = aws_iam_role.get_profile_lambda_role.name
  policy_arn = aws_iam_policy.get_profile_lambda_policy.arn
}

data "archive_file" "get_profile_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/get-profile-user-lambda"
  output_path = "${path.module}/get-profile-user-lambda.zip"
}

resource "aws_lambda_function" "get_profile_user_lambda" {
  filename         = data.archive_file.get_profile_lambda_zip.output_path
  source_code_hash = data.archive_file.get_profile_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-GetProfileUserLambda"
  role          = aws_iam_role.get_profile_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.user_table.name
    }
  }
}

# 25. Endpoint GET /profile/{user_id}
resource "aws_api_gateway_resource" "profile_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_rest_api.api.root_resource_id
  path_part   = "profile"
}

resource "aws_api_gateway_resource" "profile_by_id_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.profile_resource.id
  path_part   = "{user_id}"
}

resource "aws_api_gateway_method" "get_profile_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.profile_by_id_resource.id
  http_method   = "GET"
  authorization = "NONE" # Debería ser protegido con JWT en un futuro
}

resource "aws_api_gateway_integration" "get_profile_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.profile_by_id_resource.id
  http_method             = aws_api_gateway_method.get_profile_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.get_profile_user_lambda.invoke_arn
}

resource "aws_lambda_permission" "get_profile_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokeGetProfile"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.get_profile_user_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.get_profile_method.http_method}${aws_api_gateway_resource.profile_by_id_resource.path}"
}

# 26. Seguridad y Cómputo para la Lambda de actualizar perfil
resource "aws_iam_role" "update_profile_lambda_role" {
  name = "${var.project_name}-UpdateProfileLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{ Action = "sts:AssumeRole", Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

resource "aws_iam_policy" "update_profile_lambda_policy" {
  name = "${var.project_name}-UpdateProfileLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para ACTUALIZAR en la tabla de usuarios
      {
        Action   = ["dynamodb:UpdateItem", "dynamodb:Query"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.user_table.arn
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      },
      { 
        Action = ["sqs:SendMessage"], 
        Effect = "Allow", 
        Resource = aws_sqs_queue.notification_email_queue.arn 
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "update_profile_policy_attach" {
  role       = aws_iam_role.update_profile_lambda_role.name
  policy_arn = aws_iam_policy.update_profile_lambda_policy.arn
}

data "archive_file" "update_profile_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/update-user-lambda"
  output_path = "${path.module}/update-user-lambda.zip"
}

resource "aws_lambda_function" "update_user_lambda" {
  filename         = data.archive_file.update_profile_lambda_zip.output_path
  source_code_hash = data.archive_file.update_profile_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-UpdateUserLambda"
  role          = aws_iam_role.update_profile_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.user_table.name
       NOTIFICATION_QUEUE_URL = aws_sqs_queue.notification_email_queue.url
    }
  }
}

# 27. Endpoint PUT /profile/{user_id}
resource "aws_api_gateway_method" "update_profile_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.profile_by_id_resource.id # Reutilizamos el recurso con {user_id}
  http_method   = "PUT"
  authorization = "NONE" # Debería ser protegido con JWT
}

resource "aws_api_gateway_integration" "update_profile_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.profile_by_id_resource.id
  http_method             = aws_api_gateway_method.update_profile_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.update_user_lambda.invoke_arn
}

resource "aws_lambda_permission" "update_profile_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokeUpdateProfile"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.update_user_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.update_profile_method.http_method}${aws_api_gateway_resource.profile_by_id_resource.path}"
}

# 28. Almacenamiento: Bucket de S3 para los avatares de perfil
resource "aws_s3_bucket" "avatars_bucket" {
  bucket = "${lower(var.project_name)}-avatars-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_ownership_controls" "avatars_bucket_ownership" {
  bucket = aws_s3_bucket.avatars_bucket.id
  rule {
    object_ownership = "BucketOwnerPreferred"
  }
}

resource "aws_s3_bucket_public_access_block" "avatars_bucket_access" {
  bucket = aws_s3_bucket.avatars_bucket.id
  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

resource "aws_s3_bucket_policy" "avatars_bucket_policy" {
  bucket = aws_s3_bucket.avatars_bucket.id
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect    = "Allow",
      Principal = "*",
      Action    = "s3:GetObject",
      Resource  = "${aws_s3_bucket.avatars_bucket.arn}/*"
    }]
  })
  depends_on = [
    aws_s3_bucket_public_access_block.avatars_bucket_access,
    aws_s3_bucket_ownership_controls.avatars_bucket_ownership
  ]
}

# 29. Seguridad y Cómputo para la Lambda de subir avatar
resource "aws_iam_role" "upload_avatar_lambda_role" {
  name = "${var.project_name}-UploadAvatarLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{ Action = "sts:AssumeRole", Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

resource "aws_iam_policy" "upload_avatar_lambda_policy" {
  name = "${var.project_name}-UploadAvatarLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para ESCRIBIR en el bucket de avatares
      {
        Action   = ["s3:PutObject"],
        Effect   = "Allow",
        Resource = "${aws_s3_bucket.avatars_bucket.arn}/*"
      },
      # Permiso para ACTUALIZAR la tabla de usuarios
      {
        Action   = ["dynamodb:UpdateItem", "dynamodb:Query"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.user_table.arn
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "upload_avatar_policy_attach" {
  role       = aws_iam_role.upload_avatar_lambda_role.name
  policy_arn = aws_iam_policy.upload_avatar_lambda_policy.arn
}

data "archive_file" "upload_avatar_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/upload-avatar-user-lambda"
  output_path = "${path.module}/upload-avatar-user-lambda.zip"
}

resource "aws_lambda_function" "upload_avatar_user_lambda" {
  filename         = data.archive_file.upload_avatar_lambda_zip.output_path
  source_code_hash = data.archive_file.upload_avatar_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-UploadAvatarUserLambda"
  role          = aws_iam_role.upload_avatar_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 30 # Le damos más tiempo para procesar la imagen

  environment {
    variables = {
      TABLE_NAME    = aws_dynamodb_table.user_table.name
      AVATARS_BUCKET_NAME = aws_s3_bucket.avatars_bucket.bucket
    }
  }
}

# 30. Endpoint POST /profile/{user_id}/avatar
resource "aws_api_gateway_resource" "avatar_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.profile_by_id_resource.id # Se anida bajo /profile/{user_id}
  path_part   = "avatar"
}

resource "aws_api_gateway_method" "upload_avatar_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.avatar_resource.id
  http_method   = "POST"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "upload_avatar_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.avatar_resource.id
  http_method             = aws_api_gateway_method.upload_avatar_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.upload_avatar_user_lambda.invoke_arn
}

resource "aws_lambda_permission" "upload_avatar_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokeUploadAvatar"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.upload_avatar_user_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.upload_avatar_method.http_method}${aws_api_gateway_resource.avatar_resource.path}"
}

# --- RECURSOS PARA EL SERVICIO DE TARJETAS ---

# 7. Base de Datos: Tabla de DynamoDB para las tarjetas
resource "aws_dynamodb_table" "card_table" {
  name           = "${var.project_name}-CardTable"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "uuid"

  attribute {
    name = "uuid"
    type = "S"
  }
}

# 8. Cola SQS para las solicitudes de creación de tarjetas
resource "aws_sqs_queue" "create_request_card_queue" {
  name = "${var.project_name}-CreateRequestCardQueue"
}

# 9. Seguridad: Rol y Política de IAM para la nueva Lambda de tarjetas
resource "aws_iam_role" "card_worker_lambda_role" {
  name = "${var.project_name}-CardWorkerLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{
      Action    = "sts:AssumeRole",
      Effect    = "Allow",
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_policy" "card_worker_lambda_policy" {
  name = "${var.project_name}-CardWorkerLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para leer y borrar mensajes de la cola SQS
      {
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ],
        Effect   = "Allow",
        Resource = aws_sqs_queue.create_request_card_queue.arn
      },
      # Permiso para escribir en la nueva tabla de tarjetas
      {
        Action   = ["dynamodb:PutItem"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.card_table.arn
      },
      # Permisos para escribir logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      },
      
      {
        Action   = ["dynamodb:Query"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.user_table.arn
      },

      { 
        Action = ["sqs:SendMessage"], 
        Effect = "Allow", 
        Resource = aws_sqs_queue.notification_email_queue.arn 
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "card_worker_policy_attach" {
  role       = aws_iam_role.card_worker_lambda_role.name
  policy_arn = aws_iam_policy.card_worker_lambda_policy.arn
}

# Añade este nuevo bloque para empaquetar la segunda lambda
data "archive_file" "create_request_card_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/create-request-card-lambda"
  output_path = "${path.module}/create-request-card-lambda.zip"
}

# 10. Cómputo: Nueva Función Lambda y el "disparador" SQS
# (Aún no crearemos el .zip, solo la definición)
resource "aws_lambda_function" "create_request_card_lambda" {
  filename         = data.archive_file.create_request_card_lambda_zip.output_path
  source_code_hash = data.archive_file.create_request_card_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-CreateRequestCardLambda"
  role          = aws_iam_role.card_worker_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15 # <--- AÑADE ESTA LÍNEA (en segundos)

  environment {
    variables = {
      CARD_TABLE_NAME = aws_dynamodb_table.card_table.name
      USER_TABLE_NAME        = aws_dynamodb_table.user_table.name
      NOTIFICATION_QUEUE_URL = aws_sqs_queue.notification_email_queue.url
    }
  }
}

# 11. Disparador (Trigger): Conecta la cola SQS con la Lambda de tarjetas
resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.create_request_card_queue.arn
  function_name    = aws_lambda_function.create_request_card_lambda.arn
}

# --- RECURSOS PARA EL SERVICIO DE TARJETAS ---
# 12. Base de Datos: Tabla de DynamoDB para las transacciones
resource "aws_dynamodb_table" "transaction_table" {
  name           = "${var.project_name}-TransactionTable"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "uuid"
  range_key      = "createdAt"

  attribute {
    name = "uuid"
    type = "S"
  }

  attribute {
    name = "createdAt"
    type = "S"
  }

  attribute { 
    name = "cardId"
     type = "S" 
  }

  global_secondary_index {
    name            = "CardIdIndex"
    hash_key        = "cardId"
    range_key       = "createdAt" # Permite ordenar por fecha
    projection_type = "ALL"
  }
}

# 13. Seguridad: Rol y Política para la Lambda de compras
resource "aws_iam_role" "purchase_lambda_role" {
  name = "${var.project_name}-PurchaseLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{
      Action    = "sts:AssumeRole",
      Effect    = "Allow",
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_policy" "purchase_lambda_policy" {
  name = "${var.project_name}-PurchaseLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para LEER y ACTUALIZAR la tabla de tarjetas (para verificar y descontar saldo)
      {
        Action   = ["dynamodb:GetItem", "dynamodb:UpdateItem"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.card_table.arn
      },
      # Permiso para ESCRIBIR en la nueva tabla de transacciones
      {
        Action   = ["dynamodb:PutItem"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.transaction_table.arn
      },
      # Permisos para escribir logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Action   = ["sqs:SendMessage"],
        Effect   = "Allow",
        Resource = aws_sqs_queue.notification_email_queue.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "purchase_policy_attach" {
  role       = aws_iam_role.purchase_lambda_role.name
  policy_arn = aws_iam_policy.purchase_lambda_policy.arn
}

# 14. Cómputo: Nueva Función Lambda para procesar compras
data "archive_file" "card_purchase_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/card-purchase-lambda" # Crearemos esta carpeta después
  output_path = "${path.module}/card-purchase-lambda.zip"
}

resource "aws_lambda_function" "card_purchase_lambda" {
  filename         = data.archive_file.card_purchase_lambda_zip.output_path
  source_code_hash = data.archive_file.card_purchase_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-CardPurchaseLambda"
  role          = aws_iam_role.purchase_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15 # <--- Y AÑADE ESTA LÍNEA AQUÍ

  environment {
    variables = {
      CARD_TABLE_NAME        = aws_dynamodb_table.card_table.name
      TRANSACTION_TABLE_NAME = aws_dynamodb_table.transaction_table.name
       NOTIFICATION_QUEUE_URL = aws_sqs_queue.notification_email_queue.url
    }
  }
}

# 15. Puerta de Entrada: Nuevo endpoint para /transactions/purchase
resource "aws_api_gateway_resource" "transactions_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_rest_api.api.root_resource_id
  path_part   = "transactions"
}

resource "aws_api_gateway_resource" "purchase_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.transactions_resource.id
  path_part   = "purchase"
}

resource "aws_api_gateway_method" "purchase_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.purchase_resource.id
  http_method   = "POST"
  authorization = "NONE" # IMPORTANTE: Por ahora lo dejamos abierto, luego lo aseguraremos
}

resource "aws_api_gateway_integration" "purchase_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.purchase_resource.id
  http_method             = aws_api_gateway_method.purchase_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.card_purchase_lambda.invoke_arn
}

# Permiso para que API Gateway invoque la nueva Lambda
resource "aws_lambda_permission" "purchase_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokePurchase"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.card_purchase_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.purchase_method.http_method}${aws_api_gateway_resource.purchase_resource.path}"
}

# 16. Seguridad: Secreto para firmar los JWT
resource "aws_secretsmanager_secret" "jwt_secret" {
  name = "${var.project_name}-JwtSecret"
}

resource "aws_secretsmanager_secret_version" "jwt_secret_value" {
  secret_id     = aws_secretsmanager_secret.jwt_secret.id
  secret_string = "esta-es-una-clave-super-secreta-y-debe-ser-muy-larga" # En un caso real, usa un generador de claves seguras.
}

# 17. Infraestructura para la Lambda de Login

# Rol y política
resource "aws_iam_role" "login_lambda_role" {
  name = "${var.project_name}-LoginLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{ Action = "sts:AssumeRole", Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

resource "aws_iam_policy" "login_lambda_policy" {
  name = "${var.project_name}-LoginLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para consultar el índice de la tabla de usuarios
      {
        Action   = ["dynamodb:Query"],
        Effect   = "Allow",
        Resource = "${aws_dynamodb_table.user_table.arn}/index/EmailIndex"
      },
      # Permiso para leer el secreto del JWT
      {
        Action   = ["secretsmanager:GetSecretValue"],
        Effect   = "Allow",
        Resource = aws_secretsmanager_secret.jwt_secret.arn
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      },
      {
      Action   = ["sqs:SendMessage"],
      Effect   = "Allow",
      Resource = aws_sqs_queue.notification_email_queue.arn
    }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "login_policy_attach" {
  role       = aws_iam_role.login_lambda_role.name
  policy_arn = aws_iam_policy.login_lambda_policy.arn
}

# Empaquetado y función Lambda
data "archive_file" "login_user_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/login-user-lambda"
  output_path = "${path.module}/login-user-lambda.zip"
}

resource "aws_lambda_function" "login_user_lambda" {
  filename         = data.archive_file.login_user_lambda_zip.output_path
  source_code_hash = data.archive_file.login_user_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-LoginUserLambda"
  role          = aws_iam_role.login_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15 # <--- AÑADE ESTA LÍNEA (en segundos)

  environment {
    variables = {
      TABLE_NAME       = aws_dynamodb_table.user_table.name
      EMAIL_INDEX_NAME = "EmailIndex"
      JWT_SECRET_ID    = aws_secretsmanager_secret.jwt_secret.name
      NOTIFICATION_QUEUE_URL = aws_sqs_queue.notification_email_queue.url
    }
  }
}

# Endpoint /login en API Gateway
resource "aws_api_gateway_resource" "login_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_rest_api.api.root_resource_id
  path_part   = "login"
}

resource "aws_api_gateway_method" "login_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.login_resource.id
  http_method   = "POST"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "login_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.login_resource.id
  http_method             = aws_api_gateway_method.login_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.login_user_lambda.invoke_arn
}

resource "aws_lambda_permission" "login_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokeLogin"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.login_user_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.login_method.http_method}${aws_api_gateway_resource.login_resource.path}"
}

# 18. Seguridad y Cómputo para la Lambda de activación de tarjetas

resource "aws_iam_role" "card_activate_lambda_role" {
  name = "${var.project_name}-CardActivateLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{
      Action    = "sts:AssumeRole",
      Effect    = "Allow",
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_policy" "card_activate_lambda_policy" {
  name = "${var.project_name}-CardActivateLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para BUSCAR y ACTUALIZAR en la tabla de tarjetas
      {
        Action   = ["dynamodb:Query", "dynamodb:UpdateItem", "dynamodb:Scan"], # <-- Añade Scan aquí
        Effect   = "Allow",
        Resource = aws_dynamodb_table.card_table.arn
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      },
      { 
        Action = ["sqs:SendMessage"], 
        Effect = "Allow", 
        Resource = aws_sqs_queue.notification_email_queue.arn 
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "card_activate_policy_attach" {
  role       = aws_iam_role.card_activate_lambda_role.name
  policy_arn = aws_iam_policy.card_activate_lambda_policy.arn
}

data "archive_file" "card_activate_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/card-activate-lambda"
  output_path = "${path.module}/card-activate-lambda.zip"
}

resource "aws_lambda_function" "card_activate_lambda" {
  filename         = data.archive_file.card_activate_lambda_zip.output_path
  source_code_hash = data.archive_file.card_activate_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-CardActivateLambda"
  role          = aws_iam_role.card_activate_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15

  environment {
    variables = {
      CARD_TABLE_NAME = aws_dynamodb_table.card_table.name
      NOTIFICATION_QUEUE_URL = aws_sqs_queue.notification_email_queue.url
    }
  }
}

# 19. Puerta de Entrada: Nuevo endpoint para /card/activate
resource "aws_api_gateway_resource" "card_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_rest_api.api.root_resource_id
  path_part   = "card"
}

resource "aws_api_gateway_resource" "activate_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.card_resource.id
  path_part   = "activate"
}

resource "aws_api_gateway_method" "activate_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.activate_resource.id
  http_method   = "POST"
  authorization = "NONE" # Por ahora público, luego lo aseguraremos
}

resource "aws_api_gateway_integration" "activate_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.activate_resource.id
  http_method             = aws_api_gateway_method.activate_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.card_activate_lambda.invoke_arn
}

resource "aws_lambda_permission" "activate_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokeActivate"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.card_activate_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.activate_method.http_method}${aws_api_gateway_resource.activate_resource.path}"
}

# 20. Seguridad y Cómputo para la Lambda de guardar saldo

resource "aws_iam_role" "card_save_lambda_role" {
  name = "${var.project_name}-CardSaveLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{
      Action    = "sts:AssumeRole",
      Effect    = "Allow",
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_policy" "card_save_lambda_policy" {
  name = "${var.project_name}-CardSaveLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para LEER y ACTUALIZAR la tabla de tarjetas
      {
        Action   = ["dynamodb:GetItem", "dynamodb:UpdateItem"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.card_table.arn
      },
      # Permiso para ESCRIBIR en la tabla de transacciones
      {
        Action   = ["dynamodb:PutItem"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.transaction_table.arn
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      },
      {
         Action = ["sqs:SendMessage"],
         Effect = "Allow",
         Resource = aws_sqs_queue.notification_email_queue.arn 
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "card_save_policy_attach" {
  role       = aws_iam_role.card_save_lambda_role.name
  policy_arn = aws_iam_policy.card_save_lambda_policy.arn
}

data "archive_file" "card_save_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/card-transaction-save-lambda"
  output_path = "${path.module}/card-transaction-save-lambda.zip"
}

resource "aws_lambda_function" "card_transaction_save_lambda" {
  filename         = data.archive_file.card_save_lambda_zip.output_path
  source_code_hash = data.archive_file.card_save_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-CardTransactionSaveLambda"
  role          = aws_iam_role.card_save_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15

  environment {
    variables = {
      CARD_TABLE_NAME        = aws_dynamodb_table.card_table.name
      TRANSACTION_TABLE_NAME = aws_dynamodb_table.transaction_table.name
      NOTIFICATION_QUEUE_URL = aws_sqs_queue.notification_email_queue.url
    }
  }
}

# 21. Puerta de Entrada: Nuevo endpoint para /transactions/save/{card_id}
resource "aws_api_gateway_resource" "save_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.transactions_resource.id
  path_part   = "save"
}

resource "aws_api_gateway_resource" "save_by_card_id_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.save_resource.id
  path_part   = "{card_id}" # Parámetro en la URL
}

resource "aws_api_gateway_method" "save_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.save_by_card_id_resource.id
  http_method   = "POST"
  authorization = "NONE" # Por ahora lo dejamos abierto
}

resource "aws_api_gateway_integration" "save_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.save_by_card_id_resource.id
  http_method             = aws_api_gateway_method.save_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.card_transaction_save_lambda.invoke_arn
}

resource "aws_lambda_permission" "save_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokeSave"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.card_transaction_save_lambda.function_name
  principal     = "apigateway.amazonaws.com"

  # El source_arn debe incluir el parámetro en la ruta
  source_arn = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.save_method.http_method}${aws_api_gateway_resource.save_resource.path}/${aws_api_gateway_resource.save_by_card_id_resource.path_part}"
}

# 22. Seguridad y Cómputo para la Lambda de pago de tarjeta

resource "aws_iam_role" "card_paid_lambda_role" {
  name = "${var.project_name}-CardPaidLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{
      Action    = "sts:AssumeRole",
      Effect    = "Allow",
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_policy" "card_paid_lambda_policy" {
  name = "${var.project_name}-CardPaidLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para LEER y ACTUALIZAR la tabla de tarjetas
      {
        Action   = ["dynamodb:GetItem", "dynamodb:UpdateItem"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.card_table.arn
      },
      # Permiso para ESCRIBIR en la tabla de transacciones
      {
        Action   = ["dynamodb:PutItem"],
        Effect   = "Allow",
        Resource = aws_dynamodb_table.transaction_table.arn
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      },
      {
         Action = ["sqs:SendMessage"], 
         Effect = "Allow",
         Resource = aws_sqs_queue.notification_email_queue.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "card_paid_policy_attach" {
  role       = aws_iam_role.card_paid_lambda_role.name
  policy_arn = aws_iam_policy.card_paid_lambda_policy.arn
}

data "archive_file" "card_paid_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/card-paid-credit-card-lambda"
  output_path = "${path.module}/card-paid-credit-card-lambda.zip"
}

resource "aws_lambda_function" "card_paid_credit_card_lambda" {
  filename         = data.archive_file.card_paid_lambda_zip.output_path
  source_code_hash = data.archive_file.card_paid_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-CardPaidCreditCardLambda"
  role          = aws_iam_role.card_paid_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15

  environment {
    variables = {
      CARD_TABLE_NAME        = aws_dynamodb_table.card_table.name
      TRANSACTION_TABLE_NAME = aws_dynamodb_table.transaction_table.name
      NOTIFICATION_QUEUE_URL = aws_sqs_queue.notification_email_queue.url
    }
  }
}

# 23. Puerta de Entrada: Nuevo endpoint para /card/paid/{card_id}
resource "aws_api_gateway_resource" "paid_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.card_resource.id
  path_part   = "paid"
}

resource "aws_api_gateway_resource" "paid_by_card_id_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.paid_resource.id
  path_part   = "{card_id}"
}

resource "aws_api_gateway_method" "paid_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.paid_by_card_id_resource.id
  http_method   = "POST"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "paid_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.paid_by_card_id_resource.id
  http_method             = aws_api_gateway_method.paid_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.card_paid_credit_card_lambda.invoke_arn
}

resource "aws_lambda_permission" "paid_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokePaid"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.card_paid_credit_card_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.paid_method.http_method}${aws_api_gateway_resource.paid_resource.path}/${aws_api_gateway_resource.paid_by_card_id_resource.path_part}"
}

# 24. Almacenamiento: Bucket de S3 para guardar los reportes de transacciones
resource "random_id" "bucket_suffix" {
  byte_length = 8
}

resource "aws_s3_bucket" "transactions_report_bucket" {
  bucket = "${lower(var.project_name)}-reports-${random_id.bucket_suffix.hex}"
}
# Permite que la cuenta de AWS sea la dueña de los objetos del bucket
resource "aws_s3_bucket_ownership_controls" "report_bucket_ownership" {
  bucket = aws_s3_bucket.transactions_report_bucket.id
  rule {
    object_ownership = "BucketOwnerPreferred"
  }
}

# Desactiva el bloqueo de acceso público para este bucket
resource "aws_s3_bucket_public_access_block" "report_bucket_access" {
  bucket = aws_s3_bucket.transactions_report_bucket.id

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

# Aplica una política que hace que todos los objetos sean de solo lectura pública
resource "aws_s3_bucket_policy" "report_bucket_policy" {
  bucket = aws_s3_bucket.transactions_report_bucket.id
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect    = "Allow",
        Principal = "*",
        Action    = "s3:GetObject",
        Resource  = "${aws_s3_bucket.transactions_report_bucket.arn}/*"
      }
    ]
  })
  # Depende de los otros recursos de S3 para que se aplique en el orden correcto
  depends_on = [
    aws_s3_bucket_public_access_block.report_bucket_access,
    aws_s3_bucket_ownership_controls.report_bucket_ownership
  ]
}
# 25. Seguridad y Cómputo para la Lambda de reportes

resource "aws_iam_role" "card_report_lambda_role" {
  name = "${var.project_name}-CardReportLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{ Action = "sts:AssumeRole", Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

resource "aws_iam_policy" "card_report_lambda_policy" {
  name = "${var.project_name}-CardReportLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para CONSULTAR la tabla de transacciones
      {
        Action   = ["dynamodb:Query"],
        Effect   = "Allow",
        Resource = "${aws_dynamodb_table.transaction_table.arn}/index/*" # Permiso para consultar cualquier índice
      },
      # Permiso para ESCRIBIR en el bucket de S3
      {
        Action   = ["s3:PutObject"],
        Effect   = "Allow",
        Resource = "${aws_s3_bucket.transactions_report_bucket.arn}/*" # Permiso para todos los objetos dentro del bucket
      },
      # Permiso para ENVIAR mensajes a la cola de notificaciones
      {
        Action   = ["sqs:SendMessage"],
        Effect   = "Allow",
        # Asumimos que la cola de notificaciones se creará más adelante
        # Por ahora, usamos un comodín. En un proyecto real, referenciaríamos la cola.
        Resource = aws_sqs_queue.notification_email_queue.arn 
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "card_report_policy_attach" {
  role       = aws_iam_role.card_report_lambda_role.name
  policy_arn = aws_iam_policy.card_report_lambda_policy.arn
}

data "archive_file" "card_report_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/card-get-report-lambda"
  output_path = "${path.module}/card-get-report-lambda.zip"
}

resource "aws_lambda_function" "card_get_report_lambda" {
  filename         = data.archive_file.card_report_lambda_zip.output_path
  source_code_hash = data.archive_file.card_report_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-CardGetReportLambda"
  role          = aws_iam_role.card_report_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 30 # Le damos más tiempo por si hay muchas transacciones

  environment {
    variables = {
      TRANSACTION_TABLE_NAME = aws_dynamodb_table.transaction_table.name
      REPORTS_BUCKET_NAME    = aws_s3_bucket.transactions_report_bucket.bucket
      NOTIFICATION_QUEUE_URL = aws_sqs_queue.notification_email_queue.url 
    }
  }
}

# 26. Puerta de Entrada: Nuevo endpoint para GET /card/{card_id}
resource "aws_api_gateway_resource" "card_by_id_resource" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.card_resource.id
  path_part   = "{card_id}"
}

resource "aws_api_gateway_method" "get_card_report_method" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.card_by_id_resource.id
  http_method   = "GET"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "get_card_report_integration" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.card_by_id_resource.id
  http_method             = aws_api_gateway_method.get_card_report_method.http_method
  integration_http_method = "POST" # Lambda Proxy Integration siempre usa POST
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.card_get_report_lambda.invoke_arn
}

resource "aws_lambda_permission" "get_card_report_lambda_permission" {
  statement_id  = "AllowAPIGatewayToInvokeGetCardReport"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.card_get_report_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/${aws_api_gateway_method.get_card_report_method.http_method}${aws_api_gateway_resource.card_by_id_resource.path}"
}

# --- RECURSOS PARA EL SERVICIO DE NOTIFICACIONES ---

# 27. Cola SQS para las notificaciones por correo
resource "aws_sqs_queue" "notification_email_queue" {
  name = "${var.project_name}-NotificationEmailQueue"
}

# 28. Bucket de S3 para guardar las plantillas de correo (HTML)
resource "aws_s3_bucket" "email_templates_bucket" {
  bucket = "${lower(var.project_name)}-email-templates-${random_id.bucket_suffix.hex}"
}

# 29. Seguridad y Cómputo para la Lambda de envío de correos
resource "aws_iam_role" "send_notifications_lambda_role" {
  name = "${var.project_name}-SendNotificationsLambdaRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17",
    Statement = [{ Action = "sts:AssumeRole", Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" } }]
  })
}

resource "aws_iam_policy" "send_notifications_lambda_policy" {
  name = "${var.project_name}-SendNotificationsLambdaPolicy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      # Permiso para leer mensajes de la cola SQS
      {
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"],
        Effect   = "Allow",
        Resource = aws_sqs_queue.notification_email_queue.arn
      },
      # Permiso para leer plantillas del bucket S3
      {
        Action   = ["s3:GetObject"],
        Effect   = "Allow",
        Resource = "${aws_s3_bucket.email_templates_bucket.arn}/*"
      },

      {
        Action   = ["s3:ListBucket"],
        Effect   = "Allow",
        Resource = aws_s3_bucket.email_templates_bucket.arn // Permiso para listar el bucket
      },
      # Permiso para ENVIAR correos con SES
      {
        Action   = ["ses:SendEmail"],
        Effect   = "Allow",
        Resource = "*" # SES requiere un comodín para enviar correos
      },
      # Permisos para logs
      {
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Effect   = "Allow",
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "send_notifications_policy_attach" {
  role       = aws_iam_role.send_notifications_lambda_role.name
  policy_arn = aws_iam_policy.send_notifications_lambda_policy.arn
}

data "archive_file" "send_notifications_lambda_zip" {
  type        = "zip"
  source_dir  = "../src/send-notifications-lambda"
  output_path = "${path.module}/send-notifications-lambda.zip"
}

resource "aws_lambda_function" "send_notifications_lambda" {
  filename         = data.archive_file.send_notifications_lambda_zip.output_path
  source_code_hash = data.archive_file.send_notifications_lambda_zip.output_base64sha256
  
  function_name = "${var.project_name}-SendNotificationsLambda"
  role          = aws_iam_role.send_notifications_lambda_role.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 15

  environment {
    variables = {
      TEMPLATES_BUCKET_NAME = aws_s3_bucket.email_templates_bucket.bucket
      SENDER_EMAIL_ADDRESS  = "miguecutria4@gmail.com"
    }
  }
}

# Trigger que conecta la cola SQS con la Lambda de notificaciones
resource "aws_lambda_event_source_mapping" "notification_sqs_trigger" {
  event_source_arn = aws_sqs_queue.notification_email_queue.arn
  function_name    = aws_lambda_function.send_notifications_lambda.arn
}

# 6. Salida: Mostrar la URL de la API al final
output "api_url" {
  description = "La URL base para invocar la API"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/register"
}

output "login_api_url" {
  description = "La URL para iniciar sesión"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/login"
}

# Podríamos añadir un nuevo output para el nuevo endpoint
output "purchase_api_url" {
  description = "La URL para realizar una compra"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/transactions/purchase"
}

output "activate_card_url" {
  description = "La URL para activar una tarjeta"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/card/activate"
}

output "save_transaction_url" {
  description = "La URL para añadir saldo a una tarjeta (reemplaza {card_id})"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/transactions/save/{card_id}"
}

output "paid_card_url" {
  description = "La URL para pagar una tarjeta (reemplaza {card_id})"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/card/paid/{card_id}"
}

output "get_report_url" {
  description = "La URL para obtener un reporte (reemplaza {card_id})"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/card/{card_id}"
}

output "get_profile_url" {
  description = "La URL para obtener un perfil (reemplaza {user_id})"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/profile/{user_id}"
}

output "profile_url" {
  description = "La URL para obtener o actualizar un perfil (reemplaza {user_id})"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/profile/{user_id}"
}

output "upload_avatar_url" {
  description = "La URL para subir un avatar (reemplaza {user_id})"
  value       = "${aws_api_gateway_stage.api_stage.invoke_url}/profile/{user_id}/avatar"
}