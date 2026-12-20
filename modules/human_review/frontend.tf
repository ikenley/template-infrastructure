# ------------------------------------------------------------------------------
# Front-end: React SPA on S3 behind CloudFront; /api/* goes to API Gateway
# ------------------------------------------------------------------------------

data "aws_route53_zone" "this" {
  name         = "${var.parent_domain_name}."
  private_zone = false
}

module "acm_certificate" {
  source = "../acm_certificate"

  namespace    = var.namespace
  env          = var.env
  is_prod      = var.is_prod
  project_name = "human-review"

  domain_name      = var.domain_name
  route_53_zone_id = data.aws_route53_zone.this.zone_id

  tags = local.tags
}

# SPA routing on the S3 behavior only. The distribution-wide 403/404 ->
# index.html error responses are turned off, because they would also rewrite
# the API's own 403s and 404s into 200 HTML.
resource "aws_cloudfront_function" "spa" {
  name    = "${local.id}-spa"
  runtime = "cloudfront-js-2.0"
  comment = "Serves index.html for extensionless paths (client-side routes)"
  publish = true
  code    = <<-EOF
function handler(event) {
    var request = event.request;
    var lastSegment = request.uri.substring(request.uri.lastIndexOf('/') + 1);
    if (lastSegment.indexOf('.') === -1) {
        request.uri = '/index.html';
    }
    return request;
}
  EOF
}

module "frontend" {
  source = "../static_s3_website"

  namespace    = var.namespace
  env          = var.env
  is_prod      = var.is_prod
  project_name = "human-review"

  parent_domain_name     = var.parent_domain_name
  domain_name            = var.domain_name
  create_acm_certificate = false
  acm_certificate_arn    = module.acm_certificate.certificate_arn

  logs_bucket_name = data.aws_ssm_parameter.logs_s3_bucket_name.value

  spa_error_responses         = false
  viewer_request_function_arn = aws_cloudfront_function.spa.arn

  additional_origins = {
    "api-gateway" = {
      domain_name  = replace(module.api_lambda.api_gateway_api_endpoint, "https://", "")
      path_pattern = "/api/*"
    }
  }

  tags = local.tags
}
