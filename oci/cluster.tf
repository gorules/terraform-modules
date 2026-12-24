data "oci_containerengine_cluster_option" "main" {
  cluster_option_id              = "all"
  compartment_id                 = var.compartment_id
  should_list_all_patch_versions = true
}

data "oci_containerengine_node_pool_option" "main" {
  node_pool_option_id   = "all"
  compartment_id        = var.compartment_id
  node_pool_k8s_version = local.kubernetes_version
}

data "oci_identity_availability_domains" "main" {
  compartment_id = var.compartment_id
}

locals {
  availability_domains = [for ad in data.oci_identity_availability_domains.main.availability_domains : ad.name]

  # Zero padded so that v1.35.10 sorts after v1.35.2. The .0 versions are previews.
  kubernetes_versions = {
    for v in data.oci_containerengine_cluster_option.main.kubernetes_versions :
    join(".", [for n in split(".", trimprefix(v, "v")) : format("%04d", tonumber(n))]) => v
    if !endswith(v, ".0")
  }
  kubernetes_version = coalesce(var.cluster.kubernetes_version, terraform_data.kubernetes_version.output)

  node_image_pattern = "^Oracle-Linux-9\\.\\d+-(\\d{4}\\.\\d{2}\\.\\d{2})-\\d+-OKE-${replace(trimprefix(local.kubernetes_version, "v"), ".", "\\.")}-(\\d+)$"
  node_images = {
    for s in data.oci_containerengine_node_pool_option.main.sources :
    format("%s-%06d", regex(local.node_image_pattern, s.source_name)...) => s.image_id
    if can(regex(local.node_image_pattern, s.source_name))
  }

  # Pods must not reach the node disks over iSCSI or the instance metadata. The metadata hands out the credentials of the node.
  # Port 53 is the DNS resolver. OKE empties the filter table at every boot, so the rule is in mangle.
  # The runcmd lines are the ones OKE documents for joining the cluster.
  node_cloud_init = <<-E
    #cloud-config
    bootcmd:
      - |
        iptables -t mangle -C FORWARD -d 169.254.0.0/16 -p tcp ! --dport 53 -j DROP 2>/dev/null ||
        iptables -t mangle -I FORWARD 1 -d 169.254.0.0/16 -p tcp ! --dport 53 -j DROP
    runcmd:
      - |
        curl --fail -H "Authorization: Bearer Oracle" -L0 http://169.254.169.254/opc/v2/instance/metadata/oke_init_script | base64 --decode >/var/run/oke-init.sh
        bash /var/run/oke-init.sh
  E
}

# Newest version at creation. Later releases do not change it.
resource "terraform_data" "kubernetes_version" {
  input = local.kubernetes_versions[reverse(sort(keys(local.kubernetes_versions)))[0]]

  lifecycle {
    ignore_changes = [input]
  }
}

# Newest image for the version. Changes only with the version.
resource "terraform_data" "node_image" {
  input            = try(local.node_images[reverse(sort(keys(local.node_images)))[0]], null)
  triggers_replace = local.kubernetes_version

  lifecycle {
    ignore_changes = [input]
  }
}

resource "oci_containerengine_cluster" "main" {
  compartment_id     = var.compartment_id
  name               = local.name_prefix
  kubernetes_version = local.kubernetes_version
  type               = "ENHANCED_CLUSTER"
  vcn_id             = local.vcn_id
  freeform_tags      = local.tags

  cluster_pod_network_options {
    cni_type = "OCI_VCN_IP_NATIVE"
  }

  endpoint_config {
    is_public_ip_enabled = !var.cluster.api_internal
    subnet_id            = var.cluster.api_internal ? local.private_subnet_id : local.lb_subnet_id # needs a route to the Oracle services
    nsg_ids              = [oci_core_network_security_group.main["api"].id]
  }

  options {
    kubernetes_network_config {
      services_cidr = var.cluster.services_cidr
    }

    service_lb_config {
      freeform_tags = local.tags

      load_balancer_subnet_sets {
        subnet_ids = [local.lb_subnet_id]
        visibility = var.vcn.internal ? "PRIVATE" : "PUBLIC"
      }
    }
  }

  lifecycle {
    precondition {
      condition     = var.cluster.api_internal || !var.vcn.internal
      error_message = "vcn.internal = true needs cluster.api_internal = true."
    }

    precondition {
      condition     = var.cluster.node_image_id != null || terraform_data.node_image.output != null
      error_message = "OKE has no Oracle Linux 9 image for this Kubernetes version. Set another cluster.kubernetes_version or cluster.node_image_id."
    }
  }

  depends_on = [oci_core_network_security_group_security_rule.main]
}

resource "oci_containerengine_node_pool" "main" {
  cluster_id         = oci_containerengine_cluster.main.id
  compartment_id     = var.compartment_id
  name               = "${local.name_prefix}-nodes"
  kubernetes_version = local.kubernetes_version
  node_shape         = var.cluster.node_shape
  freeform_tags      = local.tags

  node_shape_config {
    ocpus         = var.cluster.node_ocpus
    memory_in_gbs = var.cluster.node_memory
  }

  node_source_details {
    source_type = "IMAGE"
    image_id    = coalesce(var.cluster.node_image_id, terraform_data.node_image.output)
  }

  node_metadata = {
    user_data                      = base64encode(local.node_cloud_init)
    areLegacyImdsEndpointsDisabled = "true"
  }

  node_config_details {
    size          = var.cluster.node_count
    nsg_ids       = [oci_core_network_security_group.main["nodes"].id]
    freeform_tags = local.tags

    dynamic "placement_configs" {
      for_each = local.availability_domains
      content {
        availability_domain = placement_configs.value
        subnet_id           = local.private_subnet_id
      }
    }

    node_pool_pod_network_option_details {
      cni_type       = "OCI_VCN_IP_NATIVE"
      pod_subnet_ids = [local.private_subnet_id]
      pod_nsg_ids    = [oci_core_network_security_group.main["pods"].id]
    }
  }

  # OKE replaces the nodes that no longer match, one by one. Size and tags do not count.
  node_pool_cycling_details {
    is_node_cycling_enabled = true
    cycle_modes             = ["INSTANCE_REPLACE"]
    maximum_surge           = "1"
    maximum_unavailable     = "0"
  }

  node_eviction_node_pool_settings {
    eviction_grace_duration              = "PT10M"
    is_force_delete_after_grace_duration = true
  }
}

# Lets the cluster put a certificate of OCI Certificates on a load balancer.
resource "oci_identity_policy" "certificates" {
  provider = oci.home

  compartment_id = var.compartment_id
  name           = "${local.name_prefix}-certificates-${random_id.suffix.hex}"
  description    = "The cluster attaches certificates to its load balancers"
  freeform_tags  = local.tags

  statements = [
    for access in ["read leaf-certificate-family", "manage certificate-associations"] :
    "Allow any-user to ${access} in compartment id ${var.compartment_id} where all {request.principal.type='cluster', request.principal.id='${oci_containerengine_cluster.main.id}'}"
  ]
}

# The metrics server feeds the autoscaling and needs cert-manager.
resource "oci_containerengine_addon" "cert_manager" {
  cluster_id                       = oci_containerengine_cluster.main.id
  addon_name                       = "CertManager"
  remove_addon_resources_on_delete = true

  depends_on = [oci_containerengine_node_pool.main]
}

resource "oci_containerengine_addon" "metrics_server" {
  cluster_id                       = oci_containerengine_cluster.main.id
  addon_name                       = "KubernetesMetricsServer"
  remove_addon_resources_on_delete = true

  depends_on = [oci_containerengine_addon.cert_manager]
}

data "oci_containerengine_cluster_kube_config" "main" {
  cluster_id = oci_containerengine_cluster.main.id
  endpoint   = var.cluster.api_internal ? "PRIVATE_ENDPOINT" : "PUBLIC_ENDPOINT"
}
