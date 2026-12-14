
## Prerequisites and run order

1. Use Terraform >= 1.5 and AWS provider 5.x.
2. Authenticate two AWS CLI profiles: `account-a` for account `000000000000` and `account-b` for account `111111111111`. The profiles need permissions to manage the exercise resources in their respective accounts.
3. Create the EC2 key pairs named in `terraform.tfvars` in the selected region. Replace every example AMI ID with a valid AMI for that region.
4. Bootstrap the remote-state S3 bucket and DynamoDB lock table before initializing this root configuration. The backend cannot create the resources it needs in order to initialize itself.
5. Copy `terraform.tfvars.example` to `terraform.tfvars` and `backend.hcl.example` to `backend.hcl`; replace all example values.
6. Run `terraform init -backend-config=backend.hcl`, `terraform fmt -recursive`, `terraform validate`, then review `terraform plan` before applying.

The S3 bucket should have versioning enabled, server-side encryption, public-access blocking and a restrictive bucket policy. The DynamoDB table must have a string partition key named `LockID`. The table and bucket must be in the state-management account/region selected by the team.

## Task 1 — Multi-instance EC2 provisioning

All five instances are driven from the single `ec2_instances` map variable. Each map entry supplies its own AMI, instance type, key pair, root EBS type and size, environment and owner. `worker-stage` uses `io1` with an explicit IOPS value.

Every EC2 instance receives `Name`, `Environment` and `Owner` tags. The module returns two maps keyed by instance name: instance IDs and private IPs.

### Why there are two resource blocks

Terraform requires lifecycle meta-arguments such as `prevent_destroy` to be static configuration; they cannot be conditionally set from `each.value`. Therefore, the module uses one `for_each` resource for ordinary instances and one `for_each` resource for protected instances. Both are still populated from the same single input map; there are no five hardcoded instance blocks.

`batch-prod` is the protected instance (`prevent_destroy = true`). It represents a production batch workload whose accidental deletion could interrupt scheduled processing or cause data/service recovery work. Terraform will reject a plan that destroys this instance while the lifecycle rule remains in configuration. To intentionally retire it, an authorized operator must first remove or change the lifecycle protection in a reviewed change.

## Task 2 — Remote state and locking

The root configuration declares an S3 backend and reads its non-secret settings from `backend.hcl`. The DynamoDB table name is configured as `terraform-state-locks`.

With local state, two operators working from separate local state files can both read stale state and run apply concurrently. They can attempt conflicting changes, create duplicate resources, or overwrite each other's state updates. Local state does not provide a shared lock between their machines.

With a shared S3 backend and DynamoDB locking, Terraform acquires a lock for the state before an operation that can modify it. A second operation against the same state waits or fails with a lock error rather than concurrently modifying the same state. This serializes state-writing operations for that state. Do not manually delete a lock while an operation is active; investigate and use `terraform force-unlock` only for a confirmed stale lock.

The S3 bucket and DynamoDB table must exist before `terraform init`. The backend configuration is intentionally partial because backend blocks cannot use normal Terraform input variables. For new Terraform versions that support S3 native lockfiles, teams may prefer `use_lockfile = true`; this exercise uses DynamoDB because the requirement explicitly asks for it.

## Task 3 — Multi-account IAM and cross-account access

- `group1` contains `engine` and `ci`.
- `group2` contains `alex` and `jordan`.
- `roleA` has an inline policy using `NotAction = "iam:*"` with `Resource = "*"`. It grants broad AWS service administration while excluding IAM API actions.
- `roleB` has only `sts:AssumeRole` permission, scoped to Account B's `roleC`.
- Account B's `roleC` trusts only the exact Account A `roleB` role ARN and grants S3 full access only to the configured bucket and its objects.

The group membership resources organize the users but do not, by themselves, create credentials. IAM users do not automatically receive console passwords or access keys. Console credentials and access keys are separate credentials that must be provisioned and governed deliberately.

### 1. Would I give `engine` and `ci` IAM users with access keys in production?

No, not as the default design. I would prefer short-lived credentials through IAM Roles Anywhere, a federated identity provider/OIDC, or the CI platform's OIDC integration with AWS STS. For workloads on AWS, I would use an EC2 instance profile, ECS task role or other workload role. This avoids long-lived access keys, reduces rotation burden and limits the impact of credential leakage.

If a legacy integration absolutely required an IAM user, I would create a dedicated identity with only the required permissions, store its key in an approved secrets manager, rotate it, monitor its use and prohibit sharing. For a CI pipeline specifically, OIDC federation to a narrowly scoped role is preferable to a static `ci` user access key.

### 2. Why trust roleB's specific ARN instead of Account A root?

Trusting `arn:aws:iam::000000000000:root` delegates trust to the Account A account principal. In a role trust policy, this can allow principals in Account A to be authorized to assume the role when their own identity policies permit it. It is broader than trusting one workload role.

Trusting `arn:aws:iam::000000000000:role/roleB` narrows the trusted principal to that role. This is important because the requirement says roleC must be assumable only through roleB, not by arbitrary users or other roles in Account A. Account A's roleB identity policy is also restricted to `sts:AssumeRole` on the one roleC ARN.

## Task 4 — Least-privilege policy for `ci`

The inline policy attached to user `ci` grants only:

- ECR authentication (`ecr:GetAuthorizationToken`). AWS requires `Resource: "*"` for this action.
- The ECR upload actions needed to push an image, scoped to one repository ARN.
- ECS task-definition registration/description, and service update/describe actions scoped to the one configured ECS service ARN. Task-definition registration uses `Resource: "*"` because the new task-definition revision does not exist yet when the pipeline registers it; the service actions are restricted to `ci_ecs_service_arn`.
- `iam:PassRole` only for the exact ECS task execution role and application task role, with the `iam:PassedToService` condition restricting the handoff to ECS tasks.
- `s3:GetObject` and `s3:ListBucket` for one build-artifact bucket.

Deliberately excluded: ECR repository creation/deletion, image deletion, broad ECR administration, ECS cluster/service creation or deletion, `ecs:RunTask`, `ecs:Delete*`, IAM user/role/policy administration, arbitrary `iam:PassRole`, S3 writes/deletes/listing other buckets, and broad `AdministratorAccess`. The ECS policy uses `Resource: "*"` only for task-definition registration/description in this example; the service update and describe actions are explicitly scoped to `ci_ecs_service_arn`. Review the current ECS service authorization table before production use and narrow task-definition permissions further where the task-definition family/resource ARN can be constrained safely.

**Important deployment note:** A production CI deployment normally registers a task definition, then updates one service to the new revision. If the pipeline also needs to read task definitions, add only the relevant `ecs:DescribeTaskDefinition` permission. Do not grant permissions for unrelated clusters or services.

## Task 5 — Fix the broken roleC trust and permissions policies

### Issue 1: Wrong principal ARN in the trust policy

The supplied trust policy uses:

`arn:aws:iam::000000000000:user/roleB`

That ARN identifies an IAM **user** named `roleB`, not an IAM role. The requirement is for an IAM role named `roleB`, so the principal must be:

`arn:aws:iam::000000000000:role/roleB`

The trust relationship must identify the actual role principal. An IAM role and IAM user use different ARN paths.

### Issue 2: S3 permissions are unrestricted

The supplied roleC permissions policy grants `s3:*` on `Resource = "*"`. That allows roleC to perform S3 actions against all buckets and objects that the account/resource policies otherwise permit. It violates the requirement that roleC have access to one named bucket only.

The corrected policy scopes S3 actions to both required ARN forms for the one bucket:

- `arn:aws:s3:::BUCKET_NAME` for bucket-level actions.
- `arn:aws:s3:::BUCKET_NAME/*` for object-level actions.

This exercise uses `s3:*` because the stated requirement is full access to one bucket. In production, I would narrow this further to the exact bucket and object actions the workload needs, and consider explicit controls for encryption, TLS and data access.

## Corrected standalone Terraform snippet for Task 5

```hcl
data "aws_iam_policy_document" "roleC_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::000000000000:role/roleB"]
    }
  }
}

resource "aws_iam_role" "roleC" {
  name               = "roleC"
  assume_role_policy = data.aws_iam_policy_document.roleC_trust.json
}

resource "aws_iam_role_policy" "roleC_s3" {
  name = "roleC-s3-access"
  role = aws_iam_role.roleC.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "s3:*"
      Resource = [
        "arn:aws:s3:::REPLACE_WITH_BUCKET_NAME",
        "arn:aws:s3:::REPLACE_WITH_BUCKET_NAME/*"
      ]
    }]
  })
}
```

## Security and operational caveats

- The example uses placeholder AMI IDs, key-pair names, bucket names and role ARNs. Replace them before planning or applying.
- `roleA` is intentionally powerful and should be tightly restricted to trusted administrators. `NotAction = "iam:*"` excludes IAM service actions but does not automatically make the role safe; review the resulting effective permissions and any resource policies.
- `roleB`'s trust policy allows Account A principals to assume roleB only when their identity policies allow it. For a stricter deployment, restrict roleB's trust to a named automation principal or federated identity.
- This is an exercise implementation, not a complete PCI DSS control environment. PCI scope requires broader network segmentation, logging, encryption, access reviews, vulnerability management and evidence collection.
- The CI policy is a starting point. Validate actual AWS service authorization behavior in a non-production account and tighten resource-level permissions wherever the API supports it.
