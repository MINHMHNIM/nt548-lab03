output "public_ip" {
  description = "Elastic IP cua may chu (giu nguyen qua cac lan Start Lab)"
  value       = aws_eip.may_chu.public_ip
}

output "ten_mien" {
  description = "Ten mien sslip.io tro ve Elastic IP"
  value       = local.ten_mien
}

output "grafana_url" {
  description = "Giao dien Grafana"
  value       = "https://grafana.${local.ten_mien}"
}

output "prometheus_url" {
  description = "Giao dien Prometheus"
  value       = "https://prometheus.${local.ten_mien}"
}

output "alertmanager_url" {
  description = "Giao dien Alertmanager"
  value       = "https://alertmanager.${local.ten_mien}"
}

output "ung_dung_url" {
  description = "Ung dung cua hang"
  value       = "https://cua-hang.${local.ten_mien}"
}

output "ssh_lenh" {
  description = "Lenh SSH vao may chu"
  value       = "ssh -i ~/.ssh/labsuser.pem ubuntu@${aws_eip.may_chu.public_ip}"
}
