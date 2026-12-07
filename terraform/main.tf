resource "azurerm_resource_group" "rg" {
  name     = var.resource_group_name
  location = var.location
}

# Azure Monitor Workspace — stores Prometheus metrics
resource "azurerm_monitor_workspace" "prometheus" {
  name                = "prometheus-ws-k8s"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
}

# Azure Managed Grafana — dashboards linked to Prometheus workspace
resource "azurerm_dashboard_grafana" "grafana" {
  name                              = "grafana-k8s"
  resource_group_name               = azurerm_resource_group.rg.name
  location                          = azurerm_resource_group.rg.location
  grafana_major_version             = 10
  sku                               = "Standard"

  azure_monitor_workspace_integrations {
    resource_id = azurerm_monitor_workspace.prometheus.id
  }
}

# Grant the AKS cluster identity read access to the Grafana instance
resource "azurerm_role_assignment" "grafana_admin" {
  scope                = azurerm_dashboard_grafana.grafana.id
  role_definition_name = "Grafana Admin"
  principal_id         = azurerm_kubernetes_cluster.cluster.identity[0].principal_id
}

resource "azurerm_kubernetes_cluster" "cluster" {
  name                = "cluster-k8s"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  dns_prefix          = "cluster-k8s-dns"
  kubernetes_version  = "1.36.4"
  node_resource_group = "MC_rg-k8s_cluster-k8s_canadacentral"

  # SKU — Free tier (no SLA)
  sku_tier     = "Free"
  support_plan = "KubernetesOfficial"

  # System-assigned managed identity for the cluster
  identity {
    type = "SystemAssigned"
  }

  # Disable local accounts — Entra ID only
  local_account_disabled = true

  # OIDC issuer + Workload Identity (needed for pod-to-Azure auth)
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  # Image Cleaner — removes unused images from nodes every 7 days
  image_cleaner_enabled        = true
  image_cleaner_interval_hours = 168

  # Auto-upgrade: patch versions applied automatically
  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  # Prometheus metrics — scrapes cluster and control plane metrics
  monitor_metrics {
    annotations_allowed = null
    labels_allowed      = null
  }

  # Default system node pool
  default_node_pool {
    name                  = "agentpool"
    vm_size               = "Standard_D2_v3"
    min_count             = 3
    max_count             = 5
    enable_auto_scaling   = true
    max_pods              = 30
    os_disk_size_gb       = 128
    type                  = "VirtualMachineScaleSets"
    enable_node_public_ip = false
  }

  # Networking — Azure CNI Overlay with Cilium dataplane + ACNS observability
  # Cilium: eBPF-based, L7-aware, includes Hubble for live traffic flows
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    load_balancer_sku   = "standard"
  }

  # Azure Policy addon (Gatekeeper/OPA) — enforces policies at admission
  azure_policy_enabled = true

  # Istio service mesh — mTLS, traffic management, observability
  service_mesh_profile {
    mode                             = "Istio"
    internal_ingress_gateway_enabled = true
    external_ingress_gateway_enabled = false
  }

  # Entra ID authentication with Kubernetes RBAC
  azure_active_directory_role_based_access_control {
    managed                = true
    admin_group_object_ids = [var.admin_group_object_id]
    azure_rbac_enabled     = false
  }
}

# Link Prometheus workspace to the AKS cluster for metrics collection
resource "azurerm_monitor_data_collection_rule_association" "prometheus" {
  name                    = "prometheus-dcra"
  target_resource_id      = azurerm_kubernetes_cluster.cluster.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.prometheus.id
}

resource "azurerm_monitor_data_collection_rule" "prometheus" {
  name                = "prometheus-dcr"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location

  destinations {
    monitor_account {
      monitor_account_id = azurerm_monitor_workspace.prometheus.id
      name               = "prometheus-destination"
    }
  }

  data_flow {
    streams      = ["Microsoft-PrometheusMetrics"]
    destinations = ["prometheus-destination"]
  }

  data_sources {
    prometheus_forwarder {
      streams = ["Microsoft-PrometheusMetrics"]
      name    = "prometheus-forwarder"
    }
  }
}

output "cluster_name" {
  value = azurerm_kubernetes_cluster.cluster.name
}

output "control_plane_fqdn" {
  value = azurerm_kubernetes_cluster.cluster.fqdn
}

output "oidc_issuer_url" {
  value = azurerm_kubernetes_cluster.cluster.oidc_issuer_url
}

output "grafana_endpoint" {
  value = azurerm_dashboard_grafana.grafana.endpoint
}

output "get_credentials_command" {
  value = "az aks get-credentials --name ${azurerm_kubernetes_cluster.cluster.name} --resource-group ${azurerm_resource_group.rg.name} --overwrite-existing"
}
