# The smallest stack that uses the B2 state backend and state encryption
# (ADR 0010). It creates nothing outside its own state. Other stacks copy its
# backend and encryption blocks.

terraform {
  required_version = ">= 1.8"

  # Credentials come from AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY (.env),
  # the B2 state key. Each workspace's state is at
  # env:/<workspace>/<key>; the default workspace's is at <key>.
  backend "s3" {
    bucket = "cdriehuys-homelab-tofu-state"
    key    = "tofu-hello/terraform.tfstate"
    region = "us-west-002"
    endpoints = {
      s3 = "https://s3.us-west-002.backblazeb2.com"
    }

    # B2 isn't AWS: it has no STS, no instance metadata, no account ID, and
    # its region names aren't AWS regions.
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_region_validation      = true

    # B2 doesn't accept the checksums the AWS SDK adds to uploads by default.
    skip_s3_checksum = true

    # No use_lockfile: B2 answers its If-None-Match: * writes with
    # 501 NotImplemented, so state isn't locked (ADR 0010).
  }

  # State and plans are encrypted before they leave the machine. The
  # passphrase comes from TF_VAR_state_passphrase (.env). enforced = true
  # refuses to write them unencrypted.
  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }

  required_providers {
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
  }
}

variable "state_passphrase" {
  description = "Encrypts state and plans. Password manager: \"Homelab OpenTofu state passphrase\"."
  type        = string
  sensitive   = true
}

variable "pet_length" {
  description = "Words in the pet name. Change it to see a new state version."
  type        = number
  default     = 2
}

resource "random_pet" "name" {
  length = var.pet_length
}

resource "terraform_data" "name" {
  input = random_pet.name.id
}

output "name" {
  value = terraform_data.name.output
}
