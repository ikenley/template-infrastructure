# HumanReview

Infrastructure for [HumanReview](https://github.com/ikenley/human-review): manual approval for Step Functions and agentic workflows. See the repo's `PLAN.md` for the design.

| Piece | Resource |
|---|---|
| SPA + API | CloudFront (`review.<domain>`): `/api/*` → API Gateway → API Lambda (`api_lambda` module, in the VPC); default → S3 |
| Expire handler | Lambda (same image, `dist/index-expire-lambda.handler`), invoked by one-time EventBridge Scheduler schedules the API creates in the `ik-<env>-human-review` group; failed expiries go to an SQS DLQ |
| Step Functions shim | Lambda (`sfn-shim` image). Its ARN is in SSM at `/<ns>/<env>/human-review/sfn_shim_function_arn` |
| Data | DynamoDB table (`pk`, TTL on `ttl`, PITR, deletion protection) |
| Access config | SecureString `/<ns>/<env>/human-review/access_config`, generated from variables (see below) |
| Alarms | SNS → `alarm_emails`: expire DLQ depth, reviews moved to `ERROR`, Lambda errors |
| CI/CD | ECR repos `…-api` and `…-sfn-shim`, CodeBuild project running the repo's `buildspec.yml` |

## Access config

`config.tf` builds the API's access config: the STS issuer (`sts_issuer_url`, ES384) and the auth-service Cognito issuer (RS256, `token_use: id`), plus the allowlists. The sfn-shim role is always in `allowed_machine_principals`; add other callers' **role ARNs** via the variable. Change the variables, not the parameter: Terraform owns its value. A changed config also changes the Lambdas' `ACCESS_CONFIG_SHA` env var, which replaces warm instances so the API re-reads it.

## First deploy

Lambdas are created from images tagged `bootstrap_image_tag` (default `bootstrap`), so push one to each repo first. After that, CodeBuild deploys (`image_uri` changes are ignored).

```bash
cd dev/human_review
terraform apply \
  -target=module.human_review.aws_ecr_repository.api \
  -target=module.human_review.aws_ecr_repository.sfn_shim

# From the human-review repo root. Lambda functions default to x86_64.
ACCOUNT=924586450630; REGION=us-east-1
REGISTRY=$ACCOUNT.dkr.ecr.$REGION.amazonaws.com
aws ecr get-login-password --region $REGION --profile terraform-dev | docker login --username AWS --password-stdin $REGISTRY
docker build --platform linux/amd64 --provenance=false -f api/Dockerfile-lambda -t $REGISTRY/ik-dev-human-review-api:bootstrap api
docker build --platform linux/amd64 --provenance=false -f sfn-shim/Dockerfile -t $REGISTRY/ik-dev-human-review-sfn-shim:bootstrap .
docker push $REGISTRY/ik-dev-human-review-api:bootstrap
docker push $REGISTRY/ik-dev-human-review-sfn-shim:bootstrap

cd -   # back to dev/human_review
terraform apply
```

Then confirm the SNS subscription email.

## Prerequisites

- Outbound identity federation enabled on the account (`aws iam enable-outbound-web-identity-federation`); its issuer URL is `sts_issuer_url`.
- `ses_identity` verified in SES, with the account out of the sandbox.
- Core outputs in SSM: VPC/subnets, event bus, Cognito pool and client, logs and CodePipeline buckets; auth-service domain.

## Notes

- SPA routing comes from `static_s3_website`'s default viewer-request function, on the S3 behavior only. Its distribution-wide 403/404 → `index.html` error responses (`spa_error_responses`) stay off: they'd turn the API's 403s and 404s into `200` HTML.
- Only the API Lambda is in the VPC (the `api_lambda` module requires it). The expire and shim Lambdas only call AWS APIs, so they run outside it.
- State machines that use the shim need `lambda:InvokeFunction` on it; that permission belongs to each state machine's role.
