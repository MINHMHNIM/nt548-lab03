data "aws_vpc" "mac_dinh" {
  default = true
}

data "aws_subnet" "mac_dinh" {
  vpc_id            = data.aws_vpc.mac_dinh.id
  availability_zone = var.availability_zone
  default_for_az    = true
}

data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  cong_mo = {
    ssh   = 22
    http  = 80
    https = 443
  }
  so_ip = nonsensitive(length(var.danh_sach_ip_quan_tri))
  quy_tac_vao = {
    for cap in setproduct(keys(local.cong_mo), [for i in range(local.so_ip) : tostring(i)]) :
    "${cap[0]}-${cap[1]}" => {
      ten_cong = cap[0]
      cong     = local.cong_mo[cap[0]]
      vi_tri   = tonumber(cap[1])
    }
  }
  ten_mien = "${replace(aws_eip.may_chu.public_ip, ".", "-")}.sslip.io"
}

resource "aws_security_group" "may_chu" {
  name        = "${var.ten_du_an}-sg"
  description = "May chu Lab 3: chi IP cua nhom duoc vao SSH va giao dien HTTPS"
  vpc_id      = data.aws_vpc.mac_dinh.id

  tags = {
    Name = "${var.ten_du_an}-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "tu_ip_quan_tri" {
  for_each = local.quy_tac_vao

  security_group_id = aws_security_group.may_chu.id
  description       = "${each.value.ten_cong} tu IP thanh vien so ${each.value.vi_tri + 1}"
  cidr_ipv4         = var.danh_sach_ip_quan_tri[each.value.vi_tri]
  ip_protocol       = "tcp"
  from_port         = each.value.cong
  to_port           = each.value.cong
}

resource "aws_vpc_security_group_egress_rule" "ra_internet" {
  security_group_id = aws_security_group.may_chu.id
  description       = "Tai goi apt, chart Helm, image va gui canh bao Slack, Gmail SMTP 587"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_eip" "may_chu" {
  domain = "vpc"

  tags = {
    Name = "${var.ten_du_an}-eip"
  }
}

resource "aws_instance" "may_chu" {
  #checkov:skip=CKV_AWS_88:May chu can IP public de nhom mo Grafana, Prometheus, Alertmanager qua HTTPS; SG chi mo cho IP cua nhom
  ami                    = data.aws_ssm_parameter.ubuntu.value
  instance_type          = var.instance_type
  subnet_id              = data.aws_subnet.mac_dinh.id
  vpc_security_group_ids = [aws_security_group.may_chu.id]
  key_name               = var.key_name
  iam_instance_profile   = var.iam_instance_profile
  monitoring             = true
  ebs_optimized          = true

  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    repo_url = var.repo_url
    nhanh    = var.nhanh
    ten_mien = local.ten_mien
  })
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.kich_thuoc_o_dia
    encrypted   = true
  }

  tags = {
    Name = "${var.ten_du_an}-may-chu"
  }
}

resource "aws_eip_association" "may_chu" {
  instance_id   = aws_instance.may_chu.id
  allocation_id = aws_eip.may_chu.id
}
