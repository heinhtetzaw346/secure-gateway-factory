variable "credentials" {
  description = "gcloud auth key"
  default = ""
}

variable "project" {
  description = "Project ID"
}

variable "region" {
  description = "Region to deploy the resources in"
  default = "us-central1"
}

variable "instance_type" {
  description = "instance type of the cloud-vpn-server"
  default = "e2-micro"
}

variable "gl_user" {
  type = string
  description = "gitlab user for backend"
}

variable "gl_pat" {
  type = string
  description = "gitlab pat for backend"
}

variable "network_tier" {
  type = string
  description = "gcloud network tier to use for instance"
  default = "STANDARD"
}

variable "outline" {
  type        = bool
  default     = true
  description = "Open randomized firewall port for Outline"
}

variable "ovpn" {
  type        = bool
  default     = false
  description = "Open randomized firewall port for OpenVPN"
}

variable "xray" {
  type        = bool
  default     = false
  description = "Open the configured TCP port for Xray REALITY"
}

variable "xray_port" {
  type        = number
  default     = 443
  description = "TCP port for Xray REALITY"

  validation {
    condition     = var.xray_port >= 1 && var.xray_port <= 65535
    error_message = "xray_port must be between 1 and 65535."
  }
}
