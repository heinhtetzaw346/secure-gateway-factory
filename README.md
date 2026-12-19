# Secure Gateway Factory (Multicloud provisioning with GitLab)

Create cloud gateway servers from anywhere (with pipelines), even from your phone. Made to automate the process of provisioning cloud instances and hosting secure gateway servers but this project is mainly intended for terraform and gitlab CI POC.

## Components

- OpenTofu
- Gitlab CI Pipeline
- Scripts to install secure gateway services and generate keys
- Telegram BOT API calls to notify environment changes and key delivery.

## Container Images

Custom container images are used for the pipeline jobs.

|Image Name|Dockerhub|Source|
|---|---|---|
|fureasu346/opentofu:v1.11.5|[link](https://hub.docker.com/repository/docker/fureasu346/opentofu/tags/v1.11.5)|[repo link](https://github.com/FuReAsu/docker/tree/main/opentofu)|
|fureasu346/pipeline-util:v1|[link](https://hub.docker.com/repository/docker/fureasu346/pipeline-util/tags/v1)|[repo link](https://github.com/FuReAsu/docker/tree/main/pipeline-util)|

## Gateway Installation Scripts

The pipeline uses upstream open-source installation scripts to deploy the gateway services:

|Service|Upstream Repository|Installation Script Source|
|---|---|---|
|OpenVPN|[angristan/openvpn-install](https://github.com/angristan/openvpn-install)|[openvpn-install.sh (cad603c)](https://raw.githubusercontent.com/angristan/openvpn-install/cad603c484acab3cfeb53d322e9590d7ff75fe96/openvpn-install.sh)|
|Outline Server|[Jigsaw-Code/outline-apps](https://github.com/Jigsaw-Code/outline-apps)|[install_server.sh](https://raw.githubusercontent.com/Jigsaw-Code/outline-apps/master/server_manager/install_scripts/install_server.sh)|
|Xray REALITY|[XTLS/Xray-core](https://github.com/XTLS/Xray-core)|[scripts/xray/install-xray.sh](scripts/xray/install-xray.sh)|



## Pipeline Flow

- Provision cloud compute instances
- Prepare instances (install shared tools)
- Install secure gateway servers
- Generate keys for secure gateway servers
- Tear down cloud compute instances

Gitlab CI's Input variables are utilized to provide drop down list of options to select for `cloud-provider`, `region`, `instance-type` choices. Pipeline jobs are generated according to the cloud-provider input while the other variables can be modified at runtime through job variables.

## Configuration Variables

Non-secret variables that can be modified at runtime through pipeline or job variables.

### Pipeline Inputs

These are selected when triggering the pipeline via the Gitlab CI dropdown UI.

|Variable|Default|Description|
|---|---|---|
|`cloud-provider`|`aws-ec2`|Cloud provider to use (`aws-ec2`, `aws-lightsail`, `gcp`, `do`)|
|`region`|Provider-specific|Regional deployment target|
|`instance-type`|Provider-specific|VPN server instance type|
|`outline`|`true`|Enable Outline firewall port and pipeline jobs (`true`/`false`)|
|`ovpn`|`false`|Enable OpenVPN firewall port and pipeline jobs (`true`/`false`)|
|`xray`|`false`|Enable Xray REALITY firewall, install, and key-generation jobs (`true`/`false`)|

### Provider Variables

Passed as OpenTofu variables per provider. These have defaults in the tofu configs and can be overridden through CI/CD variables.

|Variable|Provider|Default|Description|
|---|---|---|---|
|`AWS_VPC_CIDR`|AWS EC2|`10.255.255.0/24`|CIDR block for the VPN VPC|
|`GCP_NETWORK_TIER`|GCP|`STANDARD`|Network tier for the GCP instance|
|`DO_IMPORT_SSH_KEY`|DO|`true`|Whether to import the SSH key into DigitalOcean|

### SSH User Variables

Defined globally in `.gitlab-ci.yml` and used by jobs that SSH into provisioned instances.

|Variable|Default|Description|
|---|---|---|
|`AWS_EC2_SSH_USER`|`ubuntu`|SSH user for AWS EC2 instances|
|`AWS_LIGHTSAIL_SSH_USER`|`ubuntu`|SSH user for AWS Lightsail instances|
|`GCP_SSH_USER`|`vpnadmin`|SSH user for GCP instances|
|`DO_SSH_USER`|`root`|SSH user for DigitalOcean instances|

### OpenVPN Network & Key Options

Configurable when generating OpenVPN client keys in the `ovpn-key-generate` job.

|Variable|Default|Description|
|---|---|---|
|`KEY_NAMES`|`ovpn-${CI_JOB_ID}`|Comma-separated list of client key names to generate|
|`OVPN_SPLIT_TUNNEL`|`false`|Controls routing mode for client configuration (`false` = Full Tunnel, `true` = Split Tunnel)|
|`OVPN_LOCAL_DNS`|`false`|Controls DNS configuration (`false` = Use server DNS, `true` = Retain local client DNS)|

#### OpenVPN Network Modes

- **Full Tunnel Mode (`OVPN_SPLIT_TUNNEL=false`)**: Default mode. All network traffic from the client is routed through the OpenVPN gateway.
- **Split Tunnel Mode (`OVPN_SPLIT_TUNNEL=true`)**: Adds bypass routes (`route 10.0.0.0`, `route 172.16.0.0`, `route 192.168.0.0` via `net_gateway`) into the `.ovpn` client profile so private LAN traffic bypasses the VPN tunnel.
- **Local DNS Option (`OVPN_LOCAL_DNS=true`)**: Appends `pull-filter ignore "dhcp-option DNS"` to the `.ovpn` client profile so the client ignores DNS servers pushed by OpenVPN and continues using its local DNS resolver.


### Outline Key Options

Configurable when generating Outline client keys in the `outline-key-generate` job.

|Variable|Default|Description|
|---|---|---|
|`KEY_NAMES`|`outline-${CI_JOB_ID}`|Comma-separated list of access key names to generate|

### Xray Options

Configurable for the Xray REALITY install and key-generation jobs.

|Variable|Default|Description|
|---|---|---|
|`KEY_NAMES`|`xray-${CI_JOB_ID}`|Comma-separated list of client key names to generate|
|`XRAY_PORT`|`443`|Xray REALITY firewall and inbound port (OpenTofu `xray_port`)|
|`XRAY_DEST`|`www.cisco.com:443`|TLS camouflage target (`host:port`)|
|`XRAY_SNI`|`www.cisco.com`|SNI/serverName matching `XRAY_DEST`|
|`XRAY_VERSION`|latest|Optional Xray release tag to pin (for example `v26.11.9`)|

### Shared Tools

Configurable in the `install-tools` prepare job.

|Variable|Default|Description|
|---|---|---|
|`INSTALL_TOOLS`|`true`|Whether to install shared tools (e.g. vnstat, btop) on the instance|

## Implemented Cloud Providers

- AWS EC2
- AWS Lightsail
- GCP
- DigitalOcean

## Regional & Instance Availability Notes

### AWS EC2
- **T2 Instance Availability**: `t2` instance types (`t2.micro`, `t2.small`, `t2.medium`) run on older Xen-based hardware and are **unavailable** in newer Nitro-only regions. Use `t3` instances (`t3.micro`, `t3.small`, `t3.medium`) instead for the following 19 regions:
  - `eu-north-1` (Stockholm — default enabled, but Nitro-only)
  - All 18 opt-in regions: `af-south-1`, `ap-east-1`, `ap-east-2`, `ap-south-2`, `ap-southeast-3`, `ap-southeast-4`, `ap-southeast-5`, `ap-southeast-6`, `ap-southeast-7`, `ca-west-1`, `eu-central-2`, `eu-south-1`, `eu-south-2`, `il-central-1`, `me-south-1`, `me-south-2`, `me-central-1`, `mx-central-1`
- **Opt-In Regions (Manual Activation Required)**: Commercial regions launched on or after March 20, 2019 are disabled by default in AWS accounts. They must be manually activated in the AWS Console (**Account Settings > AWS Regions**) or via CLI (`aws account enable-region --region-name <region>`):
  - `af-south-1` (Cape Town), `ap-east-1` (Hong Kong), `ap-east-2` (Taipei), `ap-south-2` (Hyderabad), `ap-southeast-3` (Jakarta), `ap-southeast-4` (Melbourne), `ap-southeast-5` (Malaysia), `ap-southeast-6` (New Zealand), `ap-southeast-7` (Thailand), `ca-west-1` (Calgary), `eu-central-2` (Zurich), `eu-south-1` (Milan), `eu-south-2` (Spain), `il-central-1` (Tel Aviv), `me-south-1` (Bahrain), `me-south-2` (Saudi Arabia), `me-central-1` (UAE), `mx-central-1` (Mexico)
- **Special Partitions (Independent Accounts Required)**:
  - **AWS GovCloud (`us-gov-east-1`, `us-gov-west-1`)**: Requires dedicated AWS GovCloud credentials; standard commercial AWS credentials cannot access these regions.
  - **AWS China (`cn-north-1`, `cn-northwest-1`)**: Requires a separate AWS China account (`amazonaws.cn`) and an ICP license from the Chinese government.

### AWS Lightsail
- **Opt-In Regions (Manual Activation Required)**: Lightsail is available in 19 project regions, but 4 regions require manual account opt-in activation before resources can be provisioned:
  - `ap-east-1` (Hong Kong)
  - `ap-southeast-3` (Jakarta)
  - `ap-southeast-5` (Malaysia)
  - `eu-south-2` (Spain)
- **Bundle Availability**: All 7 generation-3 Linux bundles (`nano_3_0` through `2xlarge_3_0`) are available across all 19 supported regions once enabled.
- **Data Transfer Allowance**: Monthly included data transfer quota is reduced by 50% in `ap-south-1` (Mumbai), `ap-southeast-2` (Sydney), `ap-southeast-3` (Jakarta), `ap-southeast-5` (Malaysia), `ap-east-1` (Hong Kong), and `sa-east-1` (São Paulo).

### GCP (Google Cloud Platform)
- **Machine Type Availability**: All shared-core machine types (`e2-micro`, `e2-small`, `e2-medium`) are globally available across all 42 supported project regions.
- **Region Activation**: GCP public regions do not require manual opt-in activation; all are active once the Compute Engine API (`compute.googleapis.com`) is enabled.
- **Default Quotas in Newer Regions**: Newer regions (e.g., `africa-south1`, `me-central1`, `me-central2`, `europe-north2`, `northamerica-south1`) or newly created billing accounts may have regional CPU or IP quotas set to `0` by default. If deployment fails with quota errors, request a quota increase via **Google Cloud Console > IAM & Admin > Quotas & System Limits**.
- **Free Tier Eligibility**: Only `us-central1`, `us-east1`, and `us-west1` qualify for the Google Cloud "Always Free" `e2-micro` tier; instances in the other 39 regions incur standard billing.

## SSH Key

The ssh public key in the project is created as ssh key resource in cloud providers to provide access to the pipeline and the administrator. The matching ssh secret key is stored in CI/CD variables.

> [!IMPORTANT]
> You should generate your own ssh key pair and replace the public key as the current key in the project is unusable since there is no private counterpart available in the repo. (I am using it and I have it on local).

## Secrets

Secrets has to be stored in CI/CD variables for the pipelines to run.
Below are the required variables

|Name|Description|Purpose|
|---|---|---|
|AWS_ACCESS_KEY|AWS access key|For AWS EC2 and AWS Lightsail provider auth|
|AWS_SECRET_KEY|AWS secret key|For AWS EC2 and AWS Lightsail provider auth|
|CI_PAT|Gitlab Personal Access Token|For Gitlab tfstate backend|
|CI_USER|Gitlab username for PAT|For Gitlab tfstate backend|
|DO_TOKEN|Digital Ocean access token|For DigitalOcean provider auth|
|GCP_CREDENTIALS[<sup>1</sup>](#gcp-note)|Google cloud service account key|For GCP provider auth|
|SSH_PRIV_KEY|The private key pair to the public key in your repo|For SSH access to provisioned instances|
|TELEGRAM_BOT_TOKEN|Telegram bot API access token|For gateway Access Key delivery messages|
|TELEGRAM_CHAT_ID|Telegram bot API chat ID|For gateway Access Key delivery messages|

</br>
<a id="gcp-note"></a>
<b>[1]</b> Using service account keys is not recommended for GCP. I have used to simplest method to authenticate to GCP which is with service account keys.</br>

Generating service account keys is disabled by default on GCP projects and you need to perform the following actions to do that.</br>

First, you need to have an account that has `roles/orgpolicy.policyAdmin`. If you are the owner, just grant your account that role. After that, you can run this gcloud command to enable service account key generation:

```bash
gcloud resource-manager org-policies disable-enforce \
    iam.disableServiceAccountKeyCreation --organization=<YOUR_ORG_ID>
```
