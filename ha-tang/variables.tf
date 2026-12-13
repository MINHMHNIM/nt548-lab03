variable "region" {
  description = "Region AWS cua Learner Lab"
  type        = string
  default     = "us-east-1"
}

variable "ten_du_an" {
  description = "Tien to dat ten cho tai nguyen"
  type        = string
  default     = "nt548-lab03"
}

variable "availability_zone" {
  description = "AZ dat may chu (dung subnet mac dinh cua AZ nay)"
  type        = string
  default     = "us-east-1a"
}

variable "danh_sach_ip_quan_tri" {
  description = "IP cua cac thanh vien duoc vao SSH (22) va giao dien HTTPS (80, 443), moi IP dang x.x.x.x/32"
  type        = list(string)
  sensitive   = true

  validation {
    condition     = length(var.danh_sach_ip_quan_tri) > 0 && alltrue([for ip in var.danh_sach_ip_quan_tri : can(cidrhost(ip, 0)) && ip != "0.0.0.0/0"])
    error_message = "Moi phan tu phai la CIDR hop le (vi du 113.161.45.20/32) va khong duoc la 0.0.0.0/0."
  }
}

variable "instance_type" {
  description = "Loai may chu; k3s + Cilium + kube-prometheus-stack + cert-manager can khoang 8 GB RAM"
  type        = string
  default     = "t3.large"
}

variable "kich_thuoc_o_dia" {
  description = "Dung luong o dia goc (GB)"
  type        = number
  default     = 40
}

variable "key_name" {
  description = "Key pair co san cua Learner Lab"
  type        = string
  default     = "vockey"
}

variable "iam_instance_profile" {
  description = "Instance profile co san cua Learner Lab"
  type        = string
  default     = "LabInstanceProfile"
}

variable "repo_url" {
  description = "Repo GitHub cong khai chua ma nguon Lab 3"
  type        = string
  default     = "https://github.com/MINHMHNIM/nt548-lab03.git"
}

variable "nhanh" {
  description = "Nhanh Git dung de cai dat"
  type        = string
  default     = "main"
}
