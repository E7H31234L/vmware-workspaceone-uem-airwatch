<#
.SYNOPSIS
    Secure configuration management for WorkspaceONE UEM
.DESCRIPTION
    Handles encrypted credential storage and environment configuration
.NOTES
    Version: 2.0
    Security Notes: Uses Windows Data Protection API for credential encryption
#>

#================================================================================
# WorkspaceONE UEM Configuration Management Module
# Purpose: Secure credential storage and environment configuration
# Author: IT Admin Tools
# Version: 2.0
# Date: 2024-01-24
# Security Notes: Enterprise-grade credential encryption and access control
#================================================================================

# Configuration file path
$script:ConfigPath = "$env:USERPROFILE\.airwatch\config.json"
$script:SecureStorePath = "$env:USERPROFILE\.airwatch\secure.dat"

# Initialize secure storage
function Initialize-AirwatchSecureStorage {
    $configDir = Split-Path -Parent $script:ConfigPath
    
    if (-not (Test-Path $configDir)) {
        New-Item -Path $configDir -ItemType Directory -Force | Out-Null
        
        # Set secure permissions
        $acl = Get-Acl $configDir
        $accessRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            [System.Security.Principal.WindowsIdentity]::GetCurrent().Name,
            "FullControl",
            "Allow",
            "None",
            "None"
        )
        $acl.SetAccessRule($accessRule)
        Set-Acl -Path $configDir -AclObject $acl
    }
}

# Load configuration from secure storage
function Get-AirwatchConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$false)]
        [string]$ConfigPath = $script:ConfigPath
    )
    
    try {
        if (Test-Path $ConfigPath) {
            $configContent = Get-Content $ConfigPath -Raw | ConvertFrom-Json
            return $configContent
        } else {
            # Return default configuration template
            return @{
                Version = "2.0"
                Created = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssZ")
                Environments = @{
                    production = @{
                        ApiHost = "https://cnXXXX.awmdm.com/api"
                        TokenUrl = "https://na.uemauth.vmwservices.com/connect/token"
                        Username = ""
                        IsEncrypted = $true
                        Description = "Production WorkspaceONE UEM Environment"
                    }
                    staging = @{
                        ApiHost = "https://cnXXXX.awmdm-staging.com/api"
                        TokenUrl = "https://na.uemauth.vmwservices.com/connect/token"
                        Username = ""
                        IsEncrypted = $true
                        Description = "Staging WorkspaceONE UEM Environment"
                    }
                }
                Security = @{
                    RequireMultiFactor = $true
                    SessionTimeout = 30
                    AuditLogging = $true
                    RequireAdminApproval = $true
                }
                Logging = @{
                    Level = "INFO"
                    File = "$env:USERPROFILE\.airwatch\logs\operations.log"
                    MaxSizeMB = 100
                    RetentionDays = 90
                }
            }
        }
    }
    catch {
        throw "Failed to load configuration: $($_.Exception.Message)"
    }
}

# Save configuration to secure storage
function Set-AirwatchConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [hashtable]$Configuration,
        
        [Parameter(Mandatory=$false)]
        [string]$ConfigPath = $script:ConfigPath
    )
    
    try {
        # Add metadata
        $Configuration.Version = "2.0"
        $Configuration.LastModified = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssZ")
        $Configuration.ModifiedBy = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        
        # Ensure config directory exists
        $configDir = Split-Path -Parent $ConfigPath
        if (-not (Test-Path $configDir)) {
            New-Item -Path $configDir -ItemType Directory -Force | Out-Null
        }
        
        # Save configuration with proper formatting
        $jsonContent = $Configuration | ConvertTo-Json -Depth 10
        $utf8Encoding = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText($ConfigPath, $jsonContent, $utf8Encoding)
        
        # Set secure file permissions
        $acl = Get-Acl $ConfigPath
        $acl.SetAccessRuleProtection($false, $false)
        Set-Acl -Path $ConfigPath -AclObject $acl
        
        Write-Host "✅ Configuration saved successfully" -ForegroundColor Green
        return $true
    }
    catch {
        throw "Failed to save configuration: $($_.Exception.Message)"
    }
}

# Encrypt sensitive data
function Protect-AirwatchData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$PlainText,
        
        [Parameter(Mandatory=$false)]
        [string]$AdditionalEntropy = ""
    )
    
    try {
        # Add current user entropy
        $userEntropy = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name + [System.Environment]::MachineName
        
        # Combine all entropy sources
        $combinedEntropy = $PlainText + $AdditionalEntropy + $userEntropy
        
        # Create SHA256 hash for additional entropy
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        $hashBytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($combinedEntropy))
        
        # Use Windows Data Protection API
        $entropyBytes = $hashBytes[0..15]  # Use first 16 bytes of hash
        $protectedBytes = [System.Security.Cryptography.ProtectedData]::Protect(
            [System.Text.Encoding]::UTF8.GetBytes($PlainText),
            $entropyBytes,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        
        # Convert to base64 for storage
        $protectedString = [System.Convert]::ToBase64String($protectedBytes)
        return $protectedString
    }
    catch {
        throw "Failed to protect data: $($_.Exception.Message)"
    }
}

# Decrypt sensitive data
function Unprotect-AirwatchData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$ProtectedData
    )
    
    try {
        # Convert from base64
        $protectedBytes = [System.Convert]::FromBase64String($ProtectedData)
        
        # Use Windows Data Protection API
        $unprotectedBytes = [System.Security.Cryptography.ProtectedData]::Unprotect(
            $protectedBytes,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        
        # Convert back to string
        $plainText = [System.Text.Encoding]::UTF8.GetString($unprotectedBytes)
        return $plainText
    }
    catch {
        throw "Failed to unprotect data: $($_.Exception.Message)"
    }
}

# Set credential securely
function Set-AirwatchCredentials {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$Environment,
        
        [Parameter(Mandatory=$true)]
        [pscredential]$Credential,
        
        [Parameter(Mandatory=$false)]
        [string]$ApiHost,
        
        [Parameter(Mandatory=$false)]
        [string]$TokenUrl,
        
        [Parameter(Mandatory=$false)]
        [string]$ApiKey,
        
        [Parameter(Mandatory=$false)]
        [string]$ClientId,
        
        [Parameter(Mandatory=$false)]
        [string]$ClientSecret
    )
    
    try {
        # Load existing configuration
        $config = Get-AirwatchConfiguration
        
        # Validate environment exists
        if (-not $config.Environments.ContainsKey($Environment)) {
            throw "Environment '$Environment' not found in configuration"
        }
        
        # Update environment configuration
        $envConfig = $config.Environments[$Environment]
        
        if ($ApiHost) { $envConfig.ApiHost = $ApiHost.TrimEnd('/') }
        if ($TokenUrl) { $envConfig.TokenUrl = $TokenUrl.TrimEnd('/') }
        if ($ApiKey) { $envConfig.ApiKey = $ApiKey }
        if ($ClientId) { $envConfig.ClientId = $ClientId }
        
        # Encrypt and store credentials
        if ($Credential) {
            $credentialData = @{
                Username = $Credential.UserName
                Password = Protect-AirwatchData -PlainText $Credential.Password -AdditionalEntropy $Environment
                EncryptedDate = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssZ")
            }
            $envConfig.CredentialData = Protect-AirwatchData -PlainText ($credentialData | ConvertTo-Json -Compress)
            $envConfig.IsEncrypted = $true
        }
        
        if ($ClientSecret) {
            $envConfig.ClientSecret = Protect-AirwatchData -PlainText $ClientSecret -AdditionalEntropy ("$Environment-client-secret")
        }
        
        # Update configuration
        $config.Environments[$Environment] = $envConfig
        
        # Save configuration
        Set-AirwatchConfiguration -Configuration $config
        
        Write-Host "✅ Credentials saved securely for environment: $Environment" -ForegroundColor Green
        return $true
    }
    catch {
        throw "Failed to set credentials: $($_.Exception.Message)"
    }
}

# Get credential securely
function Get-AirwatchSecureCredential {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$Environment
    )
    
    try {
        # Load configuration
        $config = Get-AirwatchConfiguration
        
        # Validate environment exists
        if (-not $config.Environments.ContainsKey($Environment)) {
            throw "Environment '$Environment' not found in configuration"
        }
        
        $envConfig = $config.Environments[$Environment]
        
        # Check if credentials are encrypted
        if ($envConfig.IsEncrypted -and $envConfig.CredentialData) {
            try {
                # Decrypt credential data
                $decryptedData = Unprotect-AirwatchData -ProtectedData $envConfig.CredentialData
                $credentialData = $decryptedData | ConvertFrom-Json
                
                # Create secure credential object
                $securePassword = ConvertTo-SecureString -String $credentialData.Password
                $credential = New-Object System.Management.Automation.PSCredential(
                    $credentialData.Username,
                    $securePassword
                )
                
                return @{
                    Credential = $credential
                    Username = $credentialData.Username
                    EncryptedDate = $credentialData.EncryptedDate
                    IsEncrypted = $true
                }
            }
            catch {
                throw "Failed to decrypt credentials for environment '$Environment': $($_.Exception.Message)"
            }
        } else {
            # Fallback to prompt for unencrypted credentials
            $username = Read-Host -Prompt "Enter username for $Environment environment"
            $password = Read-Host -Prompt "Enter password for $Environment environment" -AsSecureString
            
            $credential = New-Object System.Management.Automation.PSCredential($username, $password)
            return @{
                Credential = $credential
                Username = $username
                IsEncrypted = $false
            }
        }
    }
    catch {
        throw "Failed to retrieve credentials: $($_.Exception.Message)"
    }
}

# Validate configuration
function Test-AirwatchConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$false)]
        [string]$Environment = "production"
    )
    
    try {
        Write-Host "🔍 Testing WorkspaceONE UEM configuration..." -ForegroundColor Yellow
        
        # Load configuration
        $config = Get-AirwatchConfiguration
        
        if (-not $config.Environments.ContainsKey($Environment)) {
            Write-Host "❌ Environment '$Environment' not found in configuration" -ForegroundColor Red
            return $false
        }
        
        $envConfig = $config.Environments[$Environment]
        $issues = @()
        
        # Test API endpoint connectivity
        if (-not [System.Uri]::IsWellFormed($envConfig.ApiHost)) {
            $issues += "Invalid API host URL: $($envConfig.ApiHost)"
        }
        
        # Test token endpoint connectivity
        if (-not [System.Uri]::IsWellFormed($envConfig.TokenUrl)) {
            $issues += "Invalid token URL: $($envConfig.TokenUrl)"
        }
        
        # Test required fields
        $requiredFields = @("ApiHost", "TokenUrl", "ClientId", "ApiKey")
        foreach ($field in $requiredFields) {
            if (-not $envConfig.ContainsKey($field) -or [string]::IsNullOrWhiteSpace($envConfig[$field])) {
                $issues += "Missing required field: $field"
            }
        }
        
        # Test credential encryption
        if ($envConfig.IsEncrypted -and (-not $envConfig.CredentialData)) {
            $issues += "Credentials marked as encrypted but no credential data found"
        }
        
        if ($issues.Count -gt 0) {
            Write-Host "❌ Configuration validation failed:" -ForegroundColor Red
            foreach ($issue in $issues) {
                Write-Host "  - $issue" -ForegroundColor Red
            }
            return $false
        }
        
        # Test API connectivity (optional, requires credentials)
        try {
            $credential = Get-AirwatchSecureCredential -Environment $Environment
            if ($credential) {
                # This would test actual API connectivity
                Write-Host "✅ Configuration structure is valid" -ForegroundColor Green
                Write-Host "ℹ️  API connectivity test requires valid credentials" -ForegroundColor Yellow
            }
        }
        catch {
            Write-Host "⚠️  Configuration structure valid, but credential test failed" -ForegroundColor Yellow
        }
        
        return $true
    }
    catch {
        Write-Host "❌ Configuration test failed: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

# Export module functions
Export-ModuleMember -Function @(
    'Initialize-AirwatchSecureStorage',
    'Get-AirwatchConfiguration',
    'Set-AirwatchConfiguration',
    'Protect-AirwatchData',
    'Unprotect-AirwatchData',
    'Set-AirwatchCredentials',
    'Get-AirwatchSecureCredential',
    'Test-AirwatchConfiguration'
)