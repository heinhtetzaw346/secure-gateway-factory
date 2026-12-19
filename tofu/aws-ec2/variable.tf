variable "instance_type" {
  default = "t2.micro"
  type = string
}

variable "region" {
  default = "ap-southeast-1"
  type = string
}

variable "gl_user" {
  type = string
  description = "gitlab user for backend"
}

variable "gl_pat" {
  type = string
  description = "gitlab pat for backend"
}

variable "access_key" {
  type = string
  description = "aws access key"
  default = ""
}

variable "secret_key" {
  type = string
  description = "aws secret key"
  default = ""
}

variable "vpc_cidr" {
  default = "10.255.255.0/24"
  type = string
  description = "VPC cidr /24"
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
