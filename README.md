# aws-s3-iam-baseline

A private S3 bucket and two least-privilege IAM roles, written as Terraform and tested by assuming each role and trying allowed and forbidden actions.

The aim is to show the access rules working, not only written down. Every result in the test section below comes from a real run.

## What it builds

Nine resources in `us-east-1`:

| Resource | Purpose |
|---|---|
| S3 bucket | Holds the objects. Named `aws-s3-iam-baseline-<account-id>` so the name is unique |
| Public access block | Turns on all four settings that stop the bucket from ever being made public |
| Default encryption | Encrypts every object at rest with AES-256 |
| Versioning | Keeps old copies when an object is overwritten or deleted |
| Bucket policy | Denies every request that is not made over HTTPS |
| Reader role | Can list the bucket and download objects |
| Reader role policy | `s3:ListBucket` on the bucket, `s3:GetObject` on the objects |
| Writer role | Can upload objects |
| Writer role policy | `s3:PutObject` on the objects |

## Design decisions

**Two kinds of policy are used on purpose.** The bucket policy is a resource policy: it sits on the bucket and applies to everyone. The role policies are identity policies: they sit on the roles. The HTTPS rule is a bucket policy because it should apply to every caller, whoever they are.

**Bucket ARN and object ARN are different.** `s3:ListBucket` acts on the bucket (`arn:aws:s3:::bucket`). `s3:GetObject` and `s3:PutObject` act on the objects inside it (`arn:aws:s3:::bucket/*`). Each policy lists the right one for each action.

**Anything not allowed is denied.** Neither role is granted delete, and the writer is not granted read or list. There is no explicit deny for those actions. They fail because nothing allows them (an implicit deny).

**Each role has a trust policy and a permissions policy.** The trust policy says who may assume the role. The permissions policy says what the role can do once assumed. Credentials from assuming a role are temporary, so there are no long-lived access keys in this project.

## Test results

Tests were run from an AWS CLI session signed in as an administrator through IAM Identity Center. The administrator assumed each role with `aws sts assume-role` and ran the commands below. The account number is replaced with `123456789012` in this README.

### Bucket policy: plain HTTP is refused

An administrator request to list the bucket over HTTP:

```
aws s3 ls s3://$B --endpoint-url http://s3.us-east-1.amazonaws.com
```

Result: `AccessDenied` for `s3:ListBucket` "with an explicit deny in a resource-based policy". Even an administrator is refused, because an explicit deny overrides any allow.

### Reader role

Confirmed identity: `arn:aws:sts::123456789012:assumed-role/aws-s3-iam-baseline-reader/test`

| Action | Result |
|---|---|
| List the bucket over HTTPS | Allowed, objects listed |
| Download an object | Allowed |
| Upload an object | `AccessDenied`: no identity-based policy allows the `s3:PutObject` action |
| Delete an object | `AccessDenied`: no identity-based policy allows the `s3:DeleteObject` action |

### Writer role

Confirmed identity: `arn:aws:sts::123456789012:assumed-role/aws-s3-iam-baseline-writer/test`

| Action | Result |
|---|---|
| Upload an object | Allowed. The uploaded `writer-upload.txt` appeared in the reader's later listing |
| List the bucket | `AccessDenied`: no identity-based policy allows the `s3:ListBucket` action |
| Download an object | `403 Forbidden` on the `HeadObject` call |
| Delete an object | `AccessDenied`: no identity-based policy allows the `s3:DeleteObject` action |

The download error is shorter than the others because `aws s3 cp` first sends a HEAD request, and a HEAD response has no body to carry the longer message. It is still a deny, because the writer has no read permission.

### What the results show

- The reader can read but not write. The writer can write but not read. Neither can delete.
- The two kinds of denial read differently. A missing allow says "no identity-based policy allows". The bucket policy says "explicit deny in a resource-based policy".

## Run it

Requires Terraform 1.5 or later and AWS credentials for an account you control.

```bash
terraform init
terraform plan
terraform apply
```

The outputs are the bucket name and the two role ARNs. To remove everything:

```bash
terraform destroy
```

`force_destroy` is set on the bucket so it can be deleted with test objects inside. That suits a lab and should not be copied to a bucket that holds real data.
After the tests, the project was destroyed with `terraform destroy`. Afterwards `terraform state list` was empty, no bucket named `aws-s3-iam-baseline-...` remained, and no IAM roles with the `aws-s3-iam-baseline` prefix remained.

## Run the tests

```bash
B=$(terraform output -raw bucket_name)
echo "hello from admin" > /tmp/test.txt
aws s3 cp /tmp/test.txt s3://$B/test.txt

assume() {
  creds=$(aws sts assume-role --role-arn "$1" --role-session-name test \
    --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' --output text) || return
  export AWS_ACCESS_KEY_ID=$(echo "$creds" | awk '{print $1}')
  export AWS_SECRET_ACCESS_KEY=$(echo "$creds" | awk '{print $2}')
  export AWS_SESSION_TOKEN=$(echo "$creds" | awk '{print $3}')
}

# reader
(
assume $(terraform output -raw reader_role_arn)
aws sts get-caller-identity --query Arn --output text
aws s3 ls s3://$B
aws s3 cp s3://$B/test.txt /tmp/downloaded.txt
aws s3 cp /tmp/test.txt s3://$B/reader-upload.txt
aws s3 rm s3://$B/test.txt
)

# writer
(
assume $(terraform output -raw writer_role_arn)
aws sts get-caller-identity --query Arn --output text
aws s3 cp /tmp/test.txt s3://$B/writer-upload.txt
aws s3 ls s3://$B
aws s3 cp s3://$B/test.txt /tmp/nope.txt
aws s3 rm s3://$B/test.txt
)
```

Each block runs in a subshell, so the temporary role credentials disappear when it ends.

## Files

| File | Contents |
|---|---|
| `providers.tf` | Terraform and provider versions, region, default tags |
| `variables.tf` | `region` and `project_name` |
| `main.tf` | Bucket, public access block, encryption, versioning, bucket policy |
| `iam.tf` | Trust policy, reader role, writer role and their permissions |
| `outputs.tf` | Bucket name and role ARNs |

## What this project does not do

- **The trust policy is broad.** It trusts the whole account root, so any identity in the account that is allowed to call `sts:AssumeRole` can assume these roles. A tighter version would name the exact identities.
- **Tests are manual.** The commands are run by hand and the results are written up here. They are not an automated test suite.
- **The delete test is narrow.** It tries to delete without a version ID. Deleting a specific object version was not tested.
- **Encryption uses the S3-managed key.** There is no customer-managed KMS key, so there is no separate key policy or key-level audit trail.
- **No access logging.** The bucket does not log requests, and CloudTrail data events are not set up.
- **State is stored locally.** `terraform.tfstate` stays on the machine that ran the apply and is not committed.
- **Versioning has no lifecycle rules.** Old versions are kept until deleted.
- **No MFA condition.** Assuming the roles does not require multi-factor authentication.

## Possible next steps

- Restrict the trust policy to named identities.
- Move state to an S3 backend with locking.
- Add a KMS key and a key policy.
- Turn on access logging and CloudTrail data events for the bucket.
- Script the tests so they run and report on their own.