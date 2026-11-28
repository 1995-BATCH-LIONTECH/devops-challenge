variable "aws_region" {
  description = "AWS region for the resources"
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnet_cidr" {
  description = "CIDR block for the public subnet"
  type        = string
  default     = "10.0.1.0/24"
}

variable "ami_id" {
  description = "AMI ID for the EC2 instance (Ubuntu 24.04 LTS placeholder)"
  type        = string
  default     = "ami-0e2c8caa4b6378d8c"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "ssh_cidr" {
  description = "Single CIDR block allowed to SSH (port 22) into the instance (e.g., 203.0.113.10/32)"
  type        = string
}

variable "app_port" {
  description = "Port on which intern-task-app listens"
  type        = number
  default     = 5000
}

variable "app_user" {
  description = "Non-root user created on the instance with passwordless sudo"
  type        = string
  default     = "appadmin"
}