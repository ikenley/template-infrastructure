variable "tags" {
  description = "A map of tags to add to all resources"
  type        = map(string)
  default     = {}
}

variable "namespace" {
  description = "Project namespace to use as a base for most resources"
}

variable "env" {
  description = "Environment used for tagging images etc."
}

variable "project_name" {
  description = "Project name to use as a base for most resources"
}

variable "is_prod" {
  description = ""
  type        = bool
}

# DNS
variable "parent_domain_name" {}

variable "domain_name" {
  description = "Base domain name e.g. example.com"
}

variable "create_acm_certificate" {
  type = bool
}
variable "acm_certificate_arn" {
  default     = null
  description = "ACM certificate ARN. If none is passed, a new cert will be created"
}

variable "path_prefix" {
  default     = ""
  description = "Default path prefix for site e.g. my-prefix"
}

variable "logs_bucket_name" {}

variable "create_index_html_function" {
  type    = bool
  default = false
}

variable "viewer_request_function_arn" {
  type        = string
  default     = null
  description = "ARN of an externally-defined CloudFront Function to associate with viewer-request on the default cache behavior. Takes precedence over create_index_html_function."
}

variable "spa_error_responses" {
  type        = bool
  default     = false
  description = "Also serve index.html (200) for every 403/404. Off by default: CloudFront error responses apply to the whole distribution, so they'd rewrite additional_origins' (APIs') own 403s and 404s into HTML. SPA routing is done by a viewer-request function on the S3 behavior instead. Only enable for a site without API origins that wants a soft-404 fallback."
}

variable "enable_blue_green" {
  type        = bool
  default     = false
  description = "When true, configures CloudFront for blue/green deployments using a KeyValueStore-backed viewer-request function. Cannot be combined with viewer_request_function_arn or create_index_html_function."
}

# Configuration for additional origins
# This is currently optimized for adding an API Gateway backend
variable "additional_origins" {
  type = map(object({
    domain_name  = string
    path_pattern = string
  }))
  default = {}
}
