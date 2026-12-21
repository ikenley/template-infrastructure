variable "tags" {
  description = "A map of tags to add to all resources"
  type        = map(string)
  default     = {}
}

variable "namespace" {
  description = "Project namespace to use as a base for most resources"
}

variable "env" {
  description = "Environment used for tagging images etc. Also the API's APP_ENV."
}

variable "is_prod" {
  type = bool
}

variable "git_repo" {
  description = "GitHub repo, owner/name"
}
variable "git_branch" {}

# DNS
variable "parent_domain_name" {}
variable "domain_name" {
  description = "Domain for the SPA and API, e.g. review.example.com"
}

# Email
variable "from_email_address" {
  description = "Sender for review emails. Must belong to ses_identity."
}
variable "ses_identity" {
  description = "Verified SES identity (domain or address) the API may send as"
}

# Access config
variable "sts_issuer_url" {
  description = "The account's outbound identity federation issuer: aws iam get-outbound-web-identity-federation-info"
}
variable "allowed_machine_principals" {
  description = "Role ARNs (token sub) allowed to create reviews, in addition to the sfn-shim role"
  type        = list(string)
  default     = []
}
variable "allowed_human_emails" {
  description = "Emails allowed to approve/deny reviews and to be notified"
  type        = list(string)
}

# Ops
variable "alarm_emails" {
  description = "Email addresses subscribed to HumanReview alarms"
  type        = list(string)
  default     = []
}
variable "log_retention_days" {
  type    = number
  default = 30
}
variable "bootstrap_image_tag" {
  description = "Tag Lambdas are created with. Push it to both ECR repos before the first full apply (see README); CodeBuild deploys real images after that."
  default     = "bootstrap"
}

# Smoke test
variable "create_smoke_test" {
  description = "Create a state machine that requests a review through the sfn-shim (see smoke_test.tf). For dev."
  type        = bool
  default     = false
}
variable "smoke_test_notify" {
  description = "Who the smoke test emails. Defaults to allowed_human_emails; must be a subset of it."
  type        = list(string)
  default     = []
}
