data "azurerm_monitor_data_collection_rule" "syslog" {
  name                = "dcr-syslog-lab"
  resource_group_name = data.azurerm_resource_group.lab.name
}

resource "azurerm_public_ip" "web" {
  name                = "pip-vm-web-01-tf"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_interface" "web" {
  name                = "nic-vm-web-01-tf"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.web.id
    private_ip_address_allocation = "Static"
    private_ip_address            = "10.0.1.4"
    public_ip_address_id          = azurerm_public_ip.web.id
  }
}

resource "azurerm_network_interface" "backend" {
  name                = "nic-vm-backend-01-tf"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.backend.id
    private_ip_address_allocation = "Static"
    private_ip_address            = "10.0.2.4"
  }
}

resource "azurerm_linux_virtual_machine" "web" {
  name                            = "vm-web-01"
  location                        = data.azurerm_resource_group.lab.location
  resource_group_name             = data.azurerm_resource_group.lab.name
  size                            = var.vm_size
  admin_username                  = var.admin_username
  network_interface_ids           = [azurerm_network_interface.web.id]
  disable_password_authentication = true
  patch_assessment_mode           = "AutomaticByPlatform"

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  identity {
    type = "SystemAssigned"
  }

  os_disk {
    name                 = "osdisk-vm-web-01-tf"
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_type
  }

  source_image_reference {
    publisher = var.image_publisher
    offer     = var.image_offer
    sku       = var.image_sku
    version   = "latest"
  }
}

resource "azurerm_linux_virtual_machine" "backend" {
  name                            = "vm-backend-01"
  location                        = data.azurerm_resource_group.lab.location
  resource_group_name             = data.azurerm_resource_group.lab.name
  size                            = var.vm_size
  admin_username                  = var.admin_username
  network_interface_ids           = [azurerm_network_interface.backend.id]
  disable_password_authentication = true
  patch_assessment_mode           = "AutomaticByPlatform"

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  identity {
    type = "SystemAssigned"
  }

  os_disk {
    name                 = "osdisk-vm-backend-01-tf"
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_type
  }

  source_image_reference {
    publisher = var.image_publisher
    offer     = var.image_offer
    sku       = var.image_sku
    version   = "latest"
  }

  depends_on = [azurerm_subnet_nat_gateway_association.backend]
}

resource "azurerm_virtual_machine_extension" "ama_web" {
  name                       = "AzureMonitorLinuxAgent"
  virtual_machine_id         = azurerm_linux_virtual_machine.web.id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorLinuxAgent"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
}

resource "azurerm_virtual_machine_extension" "ama_backend" {
  name                       = "AzureMonitorLinuxAgent"
  virtual_machine_id         = azurerm_linux_virtual_machine.backend.id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorLinuxAgent"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
}

resource "azurerm_monitor_data_collection_rule_association" "web" {
  name                    = "dcra-syslog-vm-web-01-tf"
  target_resource_id      = azurerm_linux_virtual_machine.web.id
  data_collection_rule_id = data.azurerm_monitor_data_collection_rule.syslog.id
  depends_on              = [azurerm_virtual_machine_extension.ama_web]
}

resource "azurerm_monitor_data_collection_rule_association" "backend" {
  name                    = "dcra-syslog-vm-backend-01-tf"
  target_resource_id      = azurerm_linux_virtual_machine.backend.id
  data_collection_rule_id = data.azurerm_monitor_data_collection_rule.syslog.id
  depends_on              = [azurerm_virtual_machine_extension.ama_backend]
}