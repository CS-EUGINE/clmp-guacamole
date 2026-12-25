<#
.SYNOPSIS
Deploys one Guacamole server to Azure with Terraform.

.DESCRIPTION
Each cluster gets its own Terraform workspace, so deploying a second cluster
never modifies the first. Terraform shows its plan and asks before applying.

Without -ClientId, Terraform uses your `az login` session.

.EXAMPLE
./deploy.ps1 -SubscriptionId <id> -ResourceGroupName CS-NWFSC-P -ClusterName csguacprdrndrapp -AdminCidrs 203.0.113.10/32
#>
[CmdletBinding(DefaultParameterSetName = 'AzLogin')]
param(
    [Parameter(Mandatory)] [string] $SubscriptionId,
    [Parameter(Mandatory)] [string] $ResourceGroupName,
    [Parameter(Mandatory)] [string] $ClusterName,
    [Parameter(Mandatory)] [string[]] $AdminCidrs,
    [string] $Location = 'Australia East',
    [string[]] $MysqlCidrs = @(),
    [switch] $CreateResourceGroup,

    [string] $CertPath,
    [string] $KeyPath,
    [string] $SshPrivateKeyPath = '~/.ssh/id_rsa',

    [Parameter(Mandatory, ParameterSetName = 'ServicePrincipal')] [string] $TenantId,
    [Parameter(Mandatory, ParameterSetName = 'ServicePrincipal')] [string] $ClientId,
    # Prompted for when omitted, which keeps it out of shell history.
    [Parameter(Mandatory, ParameterSetName = 'ServicePrincipal')] [securestring] $ClientSecret,

    [switch] $Destroy
)

$ErrorActionPreference = 'Stop'

function Invoke-Terraform {
    & terraform "-chdir=$PSScriptRoot/terraform" @args
    if ($LASTEXITCODE -ne 0) { throw "terraform $($args[0]) failed" }
}

function ConvertTo-TfList([string[]] $Items) {
    '[' + (($Items | Where-Object { $_ } | ForEach-Object { '"' + $_ + '"' }) -join ',') + ']'
}

$vars = @{
    ARM_SUBSCRIPTION_ID          = $SubscriptionId
    TF_VAR_resource_group_name   = $ResourceGroupName
    TF_VAR_create_resource_group = $CreateResourceGroup.IsPresent.ToString().ToLower()
    TF_VAR_location              = $Location
    TF_VAR_cluster_name          = $ClusterName
    TF_VAR_admin_cidrs           = ConvertTo-TfList $AdminCidrs
    TF_VAR_mysql_cidrs           = ConvertTo-TfList $MysqlCidrs
    TF_VAR_ssh_private_key_path  = $SshPrivateKeyPath
    TF_VAR_ssh_public_key_path   = "$SshPrivateKeyPath.pub"
}
if ($CertPath) { $vars.TF_VAR_tls_cert_path = (Resolve-Path -LiteralPath $CertPath).Path }
if ($KeyPath) { $vars.TF_VAR_tls_key_path = (Resolve-Path -LiteralPath $KeyPath).Path }
if ($ClientId) {
    $vars.ARM_TENANT_ID = $TenantId
    $vars.ARM_CLIENT_ID = $ClientId
    $vars.ARM_CLIENT_SECRET = [System.Net.NetworkCredential]::new('', $ClientSecret).Password
}

try {
    foreach ($name in $vars.Keys) { Set-Item "env:$name" $vars[$name] }

    Invoke-Terraform init -input=false
    Invoke-Terraform workspace select -or-create $ClusterName
    if ($Destroy) { Invoke-Terraform destroy } else { Invoke-Terraform apply }
}
finally {
    foreach ($name in $vars.Keys) { Remove-Item "env:$name" -ErrorAction SilentlyContinue }
}
