# Task 6: AWS deployment plan

**Status: deployment not executed.** No AWS/GCP credentials, deployment role, region, DNS zone, or production secrets are available in this workspace, so this is a concrete deployment path rather than a claim that a live service exists.

## Proposed services

- Amazon ECS Fargate for the PHP API and React/Nginx frontend; push images to Amazon ECR.
- Amazon RDS for MySQL as the primary database, in private subnets with automated backups.
- Amazon RDS for PostgreSQL only if the Task 5 variant is deployed in production.
- Application Load Balancer with HTTPS via ACM. Keep databases and API tasks private; expose the frontend through the load balancer.
- AWS Secrets Manager for DB passwords, the JWT signing secret, and any future Gemini key. Inject secrets at task start rather than baking them into images.
- CloudWatch logs and health checks for ECS tasks and the load balancer.

## Release flow

Build and tag Docker images from the repository commit, push them to ECR, then update ECS task definitions and deploy the service. A GitHub Actions workflow can assume a narrowly scoped AWS role through GitHub OIDC and run this release after the assessment branch is merged. Avoid storing long-lived AWS access keys in GitHub secrets when OIDC is available.

## Before deployment

Create the VPC, subnets, security groups, RDS instances, ECS cluster/services, ECR repositories, ALB listener, ACM certificate, and Secrets Manager entries. Apply `backend/schema.sql` as a controlled migration. Replace sample passwords in `.env.example` with generated secrets, set secure cookies behind HTTPS, and configure backups and retention. Estimate AWS charges and select a region before provisioning.

No cloud resources or CI/CD pipeline have been created from this workspace. Compose remains the reproducible local environment.
