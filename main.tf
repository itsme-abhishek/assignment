locals {
  account_a_id = "000000000000"
  account_b_id = "111111111111"

  role_b_arn = "arn:aws:iam::${local.account_a_id}:role/roleB"

  ci_policy = {
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ECRAuthentication"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "PushToOneECRRepository"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:CompleteLayerUpload",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart"
        ]
        Resource = var.ci_ecr_repository_arn
      },
      {
        Sid      = "RegisterTaskDefinition"
        Effect   = "Allow"
        Action   = ["ecs:RegisterTaskDefinition", "ecs:DescribeTaskDefinition"]
        Resource = "*"
      },
      {
        Sid    = "DeployOnlyTheNamedECSService"
        Effect = "Allow"
        Action = [
          "ecs:UpdateService",
          "ecs:DescribeServices"
        ]
        Resource = var.ci_ecs_service_arn
      },
      {
        Sid      = "PassOnlyTheTaskRoles"
        Effect   = "Allow"
        Action   = ["iam:PassRole"]
        Resource = [
          var.ci_task_execution_role_arn,
          var.ci_task_role_arn
        ]
        Condition = {
          StringEquals = {
            "iam:PassedToService" = "ecs-tasks.amazonaws.com"
          }
        }
      },
      {
        Sid      = "ReadBuildArtifacts"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "arn:aws:s3:::${var.ci_artifact_bucket}/*"
      },
      {
        Sid      = "ListBuildArtifactBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = "arn:aws:s3:::${var.ci_artifact_bucket}"
      }
    ]
  }
}

module "ec2_instances" {
  source    = "./modules/ec2"
  instances = var.ec2_instances
}

# Account A: IAM users and groups.
resource "aws_iam_user" "account_a_users" {
  provider = aws.account_a
  for_each = toset(["engine", "ci", "alex", "jordan"])
  name     = each.key
}

resource "aws_iam_group" "group1" {
  provider = aws.account_a
  name     = "group1"
}

resource "aws_iam_group" "group2" {
  provider = aws.account_a
  name     = "group2"
}

resource "aws_iam_group_membership" "group1_members" {
  provider = aws.account_a
  name     = "group1-members"
  users    = [aws_iam_user.account_a_users["engine"].name, aws_iam_user.account_a_users["ci"].name]
  group    = aws_iam_group.group1.name
}

resource "aws_iam_group_membership" "group2_members" {
  provider = aws.account_a
  name     = "group2-members"
  users    = [aws_iam_user.account_a_users["alex"].name, aws_iam_user.account_a_users["jordan"].name]
  group    = aws_iam_group.group2.name
}

# roleA: broad AWS administration, explicitly excluding IAM actions.
data "aws_iam_policy_document" "role_a_trust" {
  provider = aws.account_a
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_a_id}:root"]
    }
  }
}

resource "aws_iam_role" "roleA" {
  provider           = aws.account_a
  name               = "roleA"
  assume_role_policy = data.aws_iam_policy_document.role_a_trust.json
}

resource "aws_iam_role_policy" "role_a_admin_except_iam" {
  provider = aws.account_a
  name     = "admin-except-iam"
  role     = aws_iam_role.roleA.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      NotAction = "iam:*"
      Resource  = "*"
    }]
  })
}

data "aws_iam_policy_document" "role_b_trust" {
  provider = aws.account_a
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_a_id}:root"]
    }
  }
}

resource "aws_iam_role" "roleB" {
  provider           = aws.account_a
  name               = "roleB"
  assume_role_policy = data.aws_iam_policy_document.role_b_trust.json
}

resource "aws_iam_role_policy" "role_b_assume_rolec" {
  provider = aws.account_a
  name     = "assume-roleC-only"
  role     = aws_iam_role.roleB.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sts:AssumeRole"
      Resource = "arn:aws:iam::${local.account_b_id}:role/roleC"
    }]
  })
}

data "aws_iam_policy_document" "role_c_trust" {
  provider = aws.account_b
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = [local.role_b_arn]
    }
  }
}

resource "aws_iam_role" "roleC" {
  provider           = aws.account_b
  name               = "roleC"
  assume_role_policy = data.aws_iam_policy_document.role_c_trust.json
}

resource "aws_iam_role_policy" "role_c_single_bucket" {
  provider = aws.account_b
  name     = "roleC-single-bucket-full-access"
  role     = aws_iam_role.roleC.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "s3:*"
      Resource = [
        "arn:aws:s3:::${var.rolec_bucket_name}",
        "arn:aws:s3:::${var.rolec_bucket_name}/*"
      ]
    }]
  })
}

resource "aws_iam_user_policy" "ci_pipeline" {
  provider = aws.account_a
  name     = "ci-pipeline-minimum-permissions"
  user     = aws_iam_user.account_a_users["ci"].name
  policy   = jsonencode(local.ci_policy)
}
