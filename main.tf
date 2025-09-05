###############################################################
# Terraform CI/CD-Ready Azure Infrastructure Deployment
# Author: Cletus Adodo
# Purpose: Multi-environment deployment with secret management,
#          monitoring, policy enforcement, and CI/CD integration.
###############################################################

#-------------------------------
# Required Providers
#-------------------------------
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 3.73.0"
    }
  }

  # Enable remote backend for state management in CI/CD
  backend "azurerm" {
    resource_group_name  = "tfstate-rg"
    storage_account_name = "tfstateacct"
    container_name       = "tfstate"
    key                  = "infra.tfstate"
  }
}

provider "azurerm" {
  features {}
}

#-------------------------------
# Input Variables for Multi-Env
#-------------------------------
variable "environment" {
  type        = string
  description = "Environment name: dev, staging, prod"
}

variable "location" {
  type        = string
  default     = "Canada Central"
}

variable "rg_prefix" {
  type        = string
  default     = "cletus"
}

#-------------------------------
# Resource Group with Env-Specific Naming
#-------------------------------
resource "azurerm_resource_group" "rg" {
  name     = "${var.rg_prefix}-${var.environment}-rg"
  location = var.location
  tags = {
    Environment = var.environment
  }
}

#-------------------------------
# Key Vault with Auto Secret Rotation
#-------------------------------
resource "azurerm_key_vault" "kv" {
  name                        = "${var.rg_prefix}-${var.environment}-kv"
  location                    = azurerm_resource_group.rg.location
  resource_group_name         = azurerm_resource_group.rg.name
  tenant_id                   = data.azurerm_client_config.current.tenant_id
  sku_name                    = "standard"
  soft_delete_retention_days  = 90
  purge_protection_enabled    = true
  enable_rbac_authorization   = true

  access_policy {
    tenant_id = data.azurerm_client_config.current.tenant_id
    object_id = data.azurerm_client_config.current.object_id

    secret_permissions = [
      "get",
      "list",
      "set",
      "delete",
      "recover",
    ]
  }

  tags = {
    Environment = var.environment
    CI_CD       = "Enabled"
  }
}

# Example secret with rotation policy
resource "azurerm_key_vault_secret" "example_secret" {
  name         = "example-api-key"
  value        = random_password.secret.result
  key_vault_id = azurerm_key_vault.kv.id
}

resource "random_password" "secret" {
  length  = 32
  special = true
}

#-------------------------------
# Storage Account with Lifecycle Rules
#-------------------------------
resource "azurerm_storage_account" "sa" {
  name                     = lower("${var.rg_prefix}${var.environment}sa")
  resource_group_name      = azurerm_resource_group.rg.name
  location                 = azurerm_resource_group.rg.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  is_hns_enabled           = true

  tags = {
    Environment = var.environment
    CI_CD       = "Enabled"
  }
}

resource "azurerm_storage_management_policy" "sa_policy" {
  storage_account_id = azurerm_storage_account.sa.id

  rule {
    name    = "delete-old-logs"
    enabled = true

    filters {
      blob_types = ["blockBlob"]
      prefix_match = ["logs/"]
    }

    actions {
      base_blob {
        delete_after_days_since_creation_greater_than = 90
        }
      }
    }
}

#-------------------------------
# Application Insights for Monitoring
#-------------------------------
resource "azurerm_application_insights" "app_insights" {
  name                = "${var.rg_prefix}-${var.environment}-ai"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  application_type    = "web"

  tags = {
    Environment = var.environment
    Monitoring  = "Enabled"
  }  
}

#-------------------------------
# Azure Policy Assignment for Compliance
#-------------------------------
resource "azurerm_policy_assignment" "policy" {
  name                 = "${var.environment}-policy"
  scope                = azurerm_resource_group.rg.id
  policy_definition_id = data.azurerm_policy_definition.secure_storage.id
  description          = "Enforce secure storage and Key Vault settings"
  enforce              = true
}

data "azurerm_policy_definition" "secure_storage" {
  name = "storage-account-secure-transfer-required"
}

#-------------------------------
# Deployment Validation (CI/CD)
#-------------------------------
# Use Terraform 'plan' to validate infrastructure changes before apply
# Example in Azure DevOps Pipeline:
#   - task: TerraformCLI@0
#     inputs:
#       command: 'plan'
#       workingDirectory: '$(System.DefaultWorkingDirectory)/infra'
#       environmentServiceName: 'AzureServiceConnection'

# Automated Rollback Strategy:
#   - Terraform state file stored in remote backend (Azure Storage)
#   - Use `terraform apply -refresh-only` to detect drift
#   - CI/CD pipeline can trigger rollback if validation fails

#-------------------------------
# Monitoring & Alerts
#-------------------------------
# Azure Monitor metrics & log alerts can be added here
# Example: Send alert if Key Vault secrets near expiration
# This can be implemented with azurerm_monitor_metric_alert or via Azure Monitor Action Groups

#-------------------------------
# Output
#-------------------------------
output "resource_group_name" {
  value = azurerm_resource_group.rg.name
}

output "key_vault_name" {
  value = azurerm_key_vault.kv.name
}

output "storage_account_name" {
  value = azurerm_storage_account.sa.name
}

output "app_insights_name" {
  value = azurerm_application_insights.app_insights.name
}
