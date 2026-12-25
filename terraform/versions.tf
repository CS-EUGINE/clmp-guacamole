terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

# Credentials and subscription come from ARM_* variables (set by deploy.ps1)
# or from `az login` plus ARM_SUBSCRIPTION_ID.
provider "azurerm" {
  features {}
}
