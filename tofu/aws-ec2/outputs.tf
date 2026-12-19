output "instance_ip" {
  value = aws_instance.vpn-factory-server.public_ip
}

output "randomized_ports" {
  value = [
    random_shuffle.vpn_ports.result[0],
    random_shuffle.vpn_ports.result[1]
  ]
}

output "randomized_uuid" {
  value = random_id.suffix.hex
}

output "xray" {
  value = var.xray
}

output "xray_port" {
  value = var.xray_port
}
