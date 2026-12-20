#------------------------------------------------------------------------------
# CI/CD: ECR repos for the API image (API + expire Lambdas) and the sfn-shim
# image, and a CodeBuild project that runs the repo's buildspec.yml
#------------------------------------------------------------------------------

locals {
  codebuild_project_name = "${local.id}-codebuild-main"

  ecr_repositories = {
    api      = "${local.id}-api"
    sfn-shim = "${local.id}-sfn-shim"
  }
}

resource "aws_ecr_repository" "api" {
  name                 = local.ecr_repositories["api"]
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = local.tags
}

resource "aws_ecr_repository" "sfn_shim" {
  name                 = local.ecr_repositories["sfn-shim"]
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = local.tags
}

locals {
  ecr_repository_names = {
    api      = aws_ecr_repository.api.name
    sfn-shim = aws_ecr_repository.sfn_shim.name
  }
}

resource "aws_ecr_repository_policy" "lambda_pull" {
  for_each = local.ecr_repository_names

  repository = each.value
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "LambdaECRImageRetrievalPolicy"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
    }]
  })
}

resource "aws_ecr_lifecycle_policy" "keep_recent" {
  for_each = local.ecr_repository_names

  repository = each.value
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 5 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 5
      }
      action = { type = "expire" }
    }]
  })
}

#------------------------------------------------------------------------------
# CodeBuild
#------------------------------------------------------------------------------

resource "aws_codebuild_project" "codebuild_main" {
  name        = local.codebuild_project_name
  description = "CodeBuild project for ${local.id}"

  service_role = aws_iam_role.codebuild_main.arn

  artifacts {
    type = "NO_ARTIFACTS"
  }

  source {
    type            = "GITHUB"
    location        = "https://github.com/${var.git_repo}"
    git_clone_depth = 1
    buildspec       = "buildspec.yml"
  }

  source_version = var.git_branch

  cache {
    type  = "LOCAL"
    modes = ["LOCAL_DOCKER_LAYER_CACHE"]
  }

  vpc_config {
    vpc_id             = data.aws_ssm_parameter.vpc_id.value
    subnets            = local.private_subnets
    security_group_ids = [aws_security_group.codebuild_main.id]
  }

  environment {
    type                        = "LINUX_CONTAINER"
    compute_type                = "BUILD_GENERAL1_SMALL"
    image                       = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    image_pull_credentials_type = "CODEBUILD"
    privileged_mode             = true

    environment_variable {
      name  = "ENV"
      value = var.env
    }
    environment_variable {
      name  = "AWS_ACCOUNT_ID"
      value = local.account_id
    }
    environment_variable {
      name  = "DOCKER_USERNAME"
      value = "/docker/username"
      type  = "PARAMETER_STORE"
    }
    environment_variable {
      name  = "DOCKER_PASSWORD"
      value = "/docker/password"
      type  = "PARAMETER_STORE"
    }

    environment_variable {
      name  = "API_REPOSITORY_URL"
      value = aws_ecr_repository.api.repository_url
    }
    environment_variable {
      name  = "SFN_SHIM_REPOSITORY_URL"
      value = aws_ecr_repository.sfn_shim.repository_url
    }

    environment_variable {
      name  = "API_FUNCTION_NAME"
      value = module.api_lambda.lambda_function_name
    }
    environment_variable {
      name  = "EXPIRE_FUNCTION_NAME"
      value = aws_lambda_function.expire.function_name
    }
    environment_variable {
      name  = "SFN_SHIM_FUNCTION_NAME"
      value = aws_lambda_function.sfn_shim.function_name
    }

    environment_variable {
      name  = "SITE_S3_BUCKET_NAME"
      value = module.frontend.bucket_id
    }
    environment_variable {
      name  = "CDN_DISTRIBUTION_ID"
      value = module.frontend.cdn_distribution_id
    }
    environment_variable {
      name  = "VITE_API_URL_PREFIX"
      value = local.api_url
    }
    environment_variable {
      name  = "VITE_AUTH_API_URL_PREFIX"
      value = "https://${data.aws_ssm_parameter.auth_domain_name.value}/auth/api"
    }
  }

  tags = local.tags
}

resource "aws_security_group" "codebuild_main" {
  name        = local.codebuild_project_name
  description = "${local.codebuild_project_name} sg"
  vpc_id      = data.aws_ssm_parameter.vpc_id.value

  egress {
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    cidr_blocks      = ["0.0.0.0/0"]
    ipv6_cidr_blocks = ["::/0"]
  }

  tags = merge(local.tags, { Name = local.codebuild_project_name })
}

resource "aws_iam_role" "codebuild_main" {
  name = local.codebuild_project_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "codebuild.amazonaws.com" }
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy" "codebuild_main" {
  name = local.codebuild_project_name
  role = aws_iam_role.codebuild_main.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Vpc"
        Effect = "Allow"
        Action = [
          "ec2:CreateNetworkInterface",
          "ec2:DescribeDhcpOptions",
          "ec2:DescribeNetworkInterfaces",
          "ec2:DeleteNetworkInterface",
          "ec2:DescribeSubnets",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeVpcs",
        ]
        Resource = "*"
      },
      {
        Sid      = "VpcNetworkInterfacePermission"
        Effect   = "Allow"
        Action   = ["ec2:CreateNetworkInterfacePermission"]
        Resource = "arn:aws:ec2:${local.region}:${local.account_id}:network-interface/*"
        Condition = {
          StringEquals = { "ec2:AuthorizedService" = "codebuild.amazonaws.com" }
        }
      },
      {
        Sid    = "Logs"
        Effect = "Allow"
        Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = [
          "arn:aws:logs:${local.region}:${local.account_id}:log-group:/aws/codebuild/${local.codebuild_project_name}",
          "arn:aws:logs:${local.region}:${local.account_id}:log-group:/aws/codebuild/${local.codebuild_project_name}:*",
        ]
      },
      {
        Sid    = "CodePipelineBucket"
        Effect = "Allow"
        Action = ["s3:GetBucketAcl", "s3:GetBucketLocation", "s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"]
        Resource = [
          "arn:aws:s3:::${data.aws_ssm_parameter.code_pipeline_s3_bucket_name.value}",
          "arn:aws:s3:::${data.aws_ssm_parameter.code_pipeline_s3_bucket_name.value}/*",
        ]
      },
      {
        Sid    = "ReportGroups"
        Effect = "Allow"
        Action = [
          "codebuild:CreateReportGroup",
          "codebuild:CreateReport",
          "codebuild:UpdateReport",
          "codebuild:BatchPutCodeCoverages",
          "codebuild:BatchPutTestCases",
        ]
        Resource = ["arn:aws:codebuild:${local.region}:${local.account_id}:report-group/${local.codebuild_project_name}-*"]
      },
      {
        Sid      = "EcrAuth"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "EcrPush"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:CompleteLayerUpload",
          "ecr:DescribeImages",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
        ]
        Resource = [aws_ecr_repository.api.arn, aws_ecr_repository.sfn_shim.arn]
      },
      {
        Sid    = "DeployLambdas"
        Effect = "Allow"
        Action = ["lambda:UpdateFunctionCode", "lambda:GetFunction"]
        Resource = [
          module.api_lambda.lambda_function_arn,
          aws_lambda_function.expire.arn,
          aws_lambda_function.sfn_shim.arn,
        ]
      },
      {
        Sid      = "DockerHubCredentials"
        Effect   = "Allow"
        Action   = ["ssm:GetParameters"]
        Resource = ["arn:aws:ssm:${local.region}:${local.account_id}:parameter/docker/*"]
      },
      {
        Sid    = "SiteBucket"
        Effect = "Allow"
        Action = ["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = [
          "arn:aws:s3:::${module.frontend.bucket_id}",
          "arn:aws:s3:::${module.frontend.bucket_id}/*",
        ]
      },
      {
        Sid      = "InvalidateCdn"
        Effect   = "Allow"
        Action   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
        Resource = ["arn:aws:cloudfront::${local.account_id}:distribution/${module.frontend.cdn_distribution_id}"]
      },
    ]
  })
}
