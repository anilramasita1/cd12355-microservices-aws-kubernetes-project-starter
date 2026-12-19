# Coworking Space Analytics Service – AWS EKS Deployment

## 1. Project Overview

This project extends the Coworking Space Service with an analytics API that provides business analysts with information about user activity.

The application is containerized using Docker, built and published to Amazon Elastic Container Registry (ECR) through AWS CodeBuild, and deployed to Amazon Elastic Kubernetes Service (EKS). PostgreSQL provides persistent application data, while Amazon CloudWatch collects application and Kubernetes logs.

### Technology Stack

| Component | Technology |
|---|---|
| Application | Python 3.10, Flask |
| Database | PostgreSQL |
| Containerization | Docker |
| Container Registry | Amazon ECR |
| Build Automation | AWS CodeBuild |
| Container Orchestration | Kubernetes on Amazon EKS |
| Package Management | Helm |
| Configuration | Kubernetes ConfigMaps and Secrets |
| Monitoring and Logging | Amazon CloudWatch Container Insights |
| Source Control | GitHub |

## Prerequisites

Before deploying the project, ensure the following tools and resources are available:

- AWS CLI configured with appropriate permissions.
- Docker.
- kubectl.
- eksctl.
- Helm.
- An active AWS EKS cluster.
- An Amazon ECR repository.
- An AWS CodeBuild project connected to the GitHub repository.

The AWS resources in this implementation use the `us-east-1` region.

## 2. Architecture

The deployment follows this workflow:

```text
                   GitHub Repository
                          |
                          v
                    AWS CodeBuild
                          |
                 Build Docker Image
                          |
                          v
                    Amazon ECR
                 Versioned Image Tags
                          |
                 Kubernetes Deployment
                          |
                          v
                  Amazon EKS Cluster
                   /             \
                  /               \
          Coworking API         PostgreSQL
          Deployment             StatefulSet
               |                      |
               |                 Persistent Volume
               |                      |
               +----------+-----------+
                          |
                   Kubernetes Service
                     LoadBalancer
                          |
                     External Users

             Amazon CloudWatch Container Insights
                          |
               Application and Cluster Logs
```

The application and database run inside the EKS cluster. The application connects to PostgreSQL through an internal Kubernetes service, while external clients access the API through the Kubernetes LoadBalancer service.

CodeBuild is responsible for building and publishing container images. The Kubernetes deployment is updated separately to release a selected image version.

## 3. Repository Structure

```text
.
├── analytics/
│   ├── app.py
│   ├── config.py
│   └── requirements.txt
├── db/
│   ├── 1_create_tables.sql
│   ├── 2_seed_users.sql
│   └── 3_seed_tokens.sql
├── deployment/
│   ├── configmap.yaml
│   └── coworking.yaml
├── deployment-local/
│   ├── configmap.yaml
│   └── coworking.yaml
├── Dockerfile
├── buildspec.yml
└── README.md
```

- `analytics/`: Python analytics application and dependencies.
- `db/`: SQL scripts for database schema creation and initial data.
- `deployment/`: Kubernetes configuration for the AWS EKS environment.
- `deployment-local/`: Starter templates for local Kubernetes deployment. Database settings, image references, and Secret values must be configured for the target local environment before use.
- `Dockerfile`: Defines the application container image.
- `buildspec.yml`: Defines the AWS CodeBuild build and publishing process.

## 4. Containerization Strategy

The application uses the official `python:3.10-slim` base image to provide a lightweight Python runtime.

The Dockerfile follows these practices:

- Installs dependencies from `analytics/requirements.txt`.
- Copies application source code into the container.
- Disables unnecessary Python bytecode files and enables unbuffered output for container logging.
- Runs the application using a dedicated non-root user.
- Exposes application port `5153`.

The image is tagged with a three-part version number. This makes it possible to identify and deploy a specific application build.

## 5. Continuous Integration – AWS CodeBuild and ECR

AWS CodeBuild builds the Docker image and publishes it to Amazon ECR.

The build process is defined in `buildspec.yml` and consists of three phases.

### Pre-build

1. Retrieves the AWS account ID.
2. Constructs the ECR registry URI.
3. Authenticates Docker with Amazon ECR.

### Build

1. Builds the Docker image using the repository's Dockerfile.
2. Generates an image tag using the CodeBuild build number.
3. Tags the image with the ECR repository URI.

The current tagging convention is:

```text
1.0.<CODEBUILD_BUILD_NUMBER>
```

For example, build number `3` produces:

```text
coworking-analytics:1.0.3
```

### Post-build

The generated image is pushed to Amazon ECR.

The ECR repository used in this project is:

```text
627685241316.dkr.ecr.us-east-1.amazonaws.com/coworking-analytics
```

The CodeBuild project is named:

```text
coworking-analytics-build
```

The build process publishes images but does not automatically modify the Kubernetes Deployment.

## 6. Database Deployment – PostgreSQL

PostgreSQL is deployed using the Bitnami PostgreSQL Helm chart.

The Helm release is:

```text
coworking-db
```

The database is exposed internally through this Kubernetes service:

```text
coworking-db-postgresql
```

The application connects to PostgreSQL using the service name rather than an external IP address.

Database configuration:

| Variable | Value |
|---|---|
| DB_HOST | coworking-db-postgresql |
| DB_PORT | 5432 |
| DB_NAME | postgres |
| DB_USERNAME | postgres |
| DB_PASSWORD | Stored in Kubernetes Secret |

The database uses persistent storage through a Kubernetes PersistentVolumeClaim. The configured claim is backed by an 8 GiB EBS volume.

The SQL scripts in `db/` create the required tables and populate the database with initial records.

The database schema contains the `users` and `tokens` tables.

## 7. Kubernetes Application Deployment

The application is deployed using the manifests under `deployment/`.

### Application Deployment

The Deployment is named:

```text
coworking
```

It currently runs one replica and uses the following image:

```text
627685241316.dkr.ecr.us-east-1.amazonaws.com/coworking-analytics:1.0.3
```

### Resource Management

The container uses the following resource allocation:

| Resource | Request | Limit |
|---|---:|---:|
| CPU | 100m | 500m |
| Memory | 128Mi | 512Mi |

These values provide a reasonable starting point for a lightweight analytics API. Actual production allocations should be adjusted using observed CPU and memory utilization.

### Health Checks

Two HTTP probes are configured:

- **Liveness probe:** `/health_check` – checks whether the application is running.
- **Readiness probe:** `/readiness_check` – checks whether the application is ready to receive traffic.

Kubernetes uses these probes to detect unhealthy containers and avoid routing traffic to containers that are not ready.

### Configuration and Secrets

Non-sensitive database settings are maintained in `deployment/configmap.yaml` and injected through the `coworking-config` ConfigMap.

The database password is stored separately in a Kubernetes Secret named `coworking-secret`, using the key `DB_PASSWORD`.

The Secret is provisioned independently in the Kubernetes cluster and is intentionally excluded from the repository. The Deployment references it through `secretKeyRef`.

This prevents actual database credentials from being committed to GitHub.


**Security note:** Kubernetes Secrets are base64-encoded, not automatically encrypted by virtue of being encoded. Production deployments should use appropriate encryption at rest, restrictive RBAC permissions, and a managed secrets solution where possible. Never commit actual passwords or credentials to GitHub.

### External Access

The application is exposed through a Kubernetes Service of type `LoadBalancer`.

| Setting | Value |
|---|---|
| Service | coworking |
| Type | LoadBalancer |
| Port | 5153 |
| Target Port | 5153 |

AWS provisions an external load balancer, allowing clients to access the API without connecting directly to individual worker nodes.

## 8. Releasing a New Application Version

The release process separates image creation from deployment.

### Step 1: Update the application

Make the required source-code changes under `analytics/` and commit them to the configured GitHub branch.

### Step 2: Run CodeBuild

Start a new build using the `coworking-analytics-build` project.

CodeBuild builds the Docker image and pushes it to ECR using the generated version tag.

### Step 3: Identify the new image tag

Check the ECR repository for the image created by the latest successful build.

For example:

```text
1.0.4
```

### Step 4: Update the Kubernetes Deployment

Update the image used by the application:

```bash
kubectl set image deployment/coworking \
  coworking=627685241316.dkr.ecr.us-east-1.amazonaws.com/coworking-analytics:1.0.4
```

Alternatively, update the image field in `deployment/coworking.yaml` and apply the manifest:

```bash
kubectl apply -f deployment/coworking.yaml
```

### Step 5: Verify the rollout

```bash
kubectl rollout status deployment/coworking

kubectl get pods

kubectl describe deployment coworking
```

If the new version fails, roll back to the previous Deployment revision:

```bash
kubectl rollout undo deployment/coworking
```

For reproducible releases, use immutable version tags and retain the corresponding ECR images.

## 9. Application Verification

After deployment, verify the application through its external LoadBalancer endpoint.

### Health Check

```bash
curl http://<LOAD_BALANCER_DNS>:5153/health_check
```

Expected response:

```text
ok
```

The deployed application was verified using the AWS LoadBalancer endpoint:

```text
http://a815eba56afc84ce985f2d50d0228afe-1802237147.us-east-1.elb.amazonaws.com:5153

### Daily Usage Report

```bash
curl http://<LOAD_BALANCER_DNS>:5153/api/reports/daily_usage
```

### User Visits Report

```bash
curl http://<LOAD_BALANCER_DNS>:5153/api/reports/user_visits
```

Replace `<LOAD_BALANCER_DNS>` with the hostname returned by:

```bash
kubectl get svc coworking
```

## 10. Monitoring and Logging – Amazon CloudWatch

Amazon CloudWatch Container Insights is enabled for the EKS cluster.

The CloudWatch Observability add-on collects application logs and Kubernetes infrastructure information. Fluent Bit is used for log collection and forwarding.

The application log group is:

```text
/aws/containerinsights/my-cluster/application
```

Additional log groups include:

```text
/aws/containerinsights/my-cluster/dataplane
/aws/containerinsights/my-cluster/host
/aws/containerinsights/my-cluster/performance
```

Application logs can be inspected in the AWS Management Console under CloudWatch → Logs → Log groups.

The application logs include HTTP request information and application-level reporting messages.

During verification, the application produced successful HTTP 200 responses for `/health_check` and `/readiness_check`, and daily usage report activity was visible in CloudWatch.

## 11. Troubleshooting

| Issue | Suggested investigation |
|---|---|
| Pod is not starting | Check `kubectl describe pod` and `kubectl logs`. |
| Image pull failure | Verify the ECR image URI, image tag, and worker-node ECR permissions. |
| Database connection failure | Verify the PostgreSQL pod, service, ConfigMap, and Secret. |
| LoadBalancer is pending | Check `kubectl describe svc coworking` and AWS load balancer provisioning events. |
| Application is not ready | Inspect readiness probe results and application logs. |
| Logs are missing | Verify CloudWatch add-on status, CloudWatch agent, Fluent Bit, and log group ingestion. |
| Deployment rollout fails | Use `kubectl rollout status` and `kubectl rollout history`. |

Useful commands:

```bash
kubectl get pods
kubectl get svc
kubectl get deployments
kubectl get pvc
kubectl get events --sort-by=.metadata.creationTimestamp
kubectl logs deployment/coworking
kubectl describe deployment coworking
```

## 12. Infrastructure Recommendations

### CPU and Memory Allocation

The application uses a CPU request of `100m` and a memory request of `128Mi`, with limits of `500m` CPU and `512Mi` memory. These values are suitable initial allocations for a lightweight analytics workload, but should be validated against actual usage and adjusted as traffic grows.

### Recommended AWS Instance Type

For a small demonstration or development environment, `t3.small` worker nodes provide a cost-conscious starting point. They offer 2 vCPUs and 2 GiB of memory per instance, although Kubernetes system components and other workloads also consume these resources. Production sizing should be based on measured workload demand, availability requirements, and expected traffic.

### Cost Optimization

Use smaller or fewer worker nodes when workload requirements permit, and enable cluster autoscaling for environments with variable demand. For non-production workloads, consider Spot Instances for suitable stateless workloads and schedule development clusters to stop or be deleted when not in use. Remove unused load balancers, EBS volumes, snapshots, and other billable resources after testing, while retaining any data that must be preserved.

## 13. Deployment Evidence

The project submission should include screenshots demonstrating:

1. Successful AWS CodeBuild execution.
2. Amazon ECR repository showing the versioned application image.
3. `kubectl get svc` output.
4. `kubectl get pods` output.
5. `kubectl describe svc coworking-db-postgresql` output.
6. `kubectl describe deployment coworking` output.
7. Kubernetes configuration files used for deployment.
8. Amazon CloudWatch application logs.
9. Successful application health-check and analytics API responses.

These screenshots provide evidence of the build, image publishing, Kubernetes deployment, database connectivity, and centralized logging workflow.

## 14. Conclusion

This project demonstrates a container-based application delivery workflow using AWS CodeBuild, Amazon ECR, Amazon EKS, Helm, Kubernetes, and Amazon CloudWatch.

The separation of image building, image storage, and Kubernetes deployment makes it possible to build, version, verify, and release application updates in a controlled manner. Kubernetes health probes, resource requests and limits, persistent database storage, and centralized logging provide a foundation for operating the service reliably.