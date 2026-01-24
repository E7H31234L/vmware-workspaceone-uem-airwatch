<#
.SYNOPSIS
    VMware WorkspaceONE UEM Device Management Module
.DESCRIPTION
    Secure PowerShell module for managing WorkspaceONE UEM/Airwatch devices
.NOTES
    Version: 2.0
    Author: IT Admin Tools
    Created: 2024-01-24
    Security Notes: Enterprise-grade credential management and audit logging
.LINK
    https://github.com/E7H31234L/VMware-WorkspaceONE-UEM-Airwatch
.EXAMPLE
    Initialize-AirwatchEnvironment
    $credential = Get-AirwatchCredentials
    Remove-AirwatchDevice -DeviceId "12345" -SearchBy "SerialNumber" -Credential $credential
#>

#================================================================================
# VMware WorkspaceONE UEM Device Management Module
# Purpose: Secure enterprise mobility device administration
# Author: IT Admin Tools
# Version: 2.0
# Date: 2024-01-24
# Requirements: PowerShell 5.1+, WorkspaceONE UEM Admin Console Access
# Security Notes: Handles sensitive enterprise data - requires proper authorization
#================================================================================

# Module variables
$script:Config = $MyInvocation.MyCommand.Path
$script:Dir = Split-Path -Parent $script:Config

# Import logging module
Import-Module (Join-Path $script:Dir "Airwatch-Logging.psm1") -Force

# Credential management
$script:CredentialCache = @{}
$script:ApiEndpoints = @{}

# Initialize module with security checks
function Initialize-AirwatchEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$false)]
        [string]$ConfigPath = "$env:USERPROFILE\.airwatch\config.json"
    )
    
    Write-AirwatchLog "Initializing WorkspaceONE UEM environment..." -Level INFO
    
    # Validate PowerShell version
    if ($PSVersionTable.PSVersion.Major -lt 5) {
        throw "PowerShell 5.0 or higher required. Current version: $($PSVersionTable.PSVersion)"
    }
    
    # Check for required modules
    $requiredModules = @("Microsoft.PowerShell.Utility")
    foreach ($module in $requiredModules) {
        if (-not (Get-Module -Name $module -ListAvailable)) {
            throw "Required module not found: $module"
        }
    }
    
    # Load configuration
    if (Test-Path $ConfigPath) {
        Load-AirwatchConfiguration -ConfigPath $ConfigPath
        Write-AirwatchLog "Configuration loaded from: $ConfigPath" -Level INFO
    } else {
        Write-AirwatchLog "Configuration file not found. Use Set-AirwatchConfiguration to create one." -Level WARN
    }
    
    Write-AirwatchLog "WorkspaceONE UEM environment initialized successfully" -Level SUCCESS
}

# Secure credential retrieval
function Get-AirwatchCredentials {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$false)]
        [string]$Environment = "production"
    )
    
    Write-AirwatchLog "Retrieving credentials for environment: $Environment" -Level INFO
    
    # Check cached credentials first
    if ($script:CredentialCache.ContainsKey($Environment)) {
        $cached = $script:CredentialCache[$Environment]
        if ($cached.Expiry -gt (Get-Date)) {
            Write-AirwatchLog "Using cached credentials (expires: $($cached.Expiry))" -Level DEBUG
            return $cached.Credential
        }
    }
    
    # Load from secure storage or prompt user
    try {
        $config = Get-AirwatchConfiguration
        
        if ($config.Environments.ContainsKey($Environment)) {
            $envConfig = $config.Environments[$Environment]
            
            # Decrypt credentials if encrypted
            if ($envConfig.IsEncrypted) {
                $credential = ConvertTo-SecureString -EncryptedString $envConfig.CredentialData
            } else {
                # Fallback to secure prompt
                $credential = Get-Credential -Message "WorkspaceONE UEM $Environment Credentials" -UserName $envConfig.Username
            }
            
            # Cache the credentials
            $cacheEntry = @{
                Credential = $credential
                Expiry = (Get-Date).AddMinutes(30)
            }
            $script:CredentialCache[$Environment] = $cacheEntry
            
            Write-AirwatchLog "Credentials retrieved and cached for 30 minutes" -Level INFO
            return $credential
        } else {
            throw "Environment '$Environment' not found in configuration"
        }
    }
    catch {
        Write-AirwatchLog "Failed to retrieve credentials: $($_.Exception.Message)" -Level ERROR
        throw
    }
}

# Secure device deletion with comprehensive validation
function Remove-AirwatchDevice {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact='High')]
    param(
        [Parameter(Mandatory=$true, ValueFromPipeline=$true)]
        [string[]]$DeviceId,
        
        [Parameter(Mandatory=$true)]
        [ValidateSet("MacAddress", "Udid", "SerialNumber", "ImeiNumber")]
        [string]$SearchBy,
        
        [Parameter(Mandatory=$false)]
        [pscredential]$Credential = $null,
        
        [Parameter(Mandatory=$false)]
        [string]$Environment = "production",
        
        [Parameter(Mandatory=$false)]
        [switch]$Force,
        
        [Parameter(Mandatory=$false)]
        [switch]$BatchMode
    )
    
    begin {
        # Input validation
        $validatedDevices = @()
        foreach ($id in $DeviceId) {
            if (Test-AirwatchDeviceId -DeviceId $id -SearchBy $SearchBy) {
                $validatedDevices += @{
                    DeviceId = $id
                    SearchBy = $SearchBy
                    OriginalInput = $id
                }
            } else {
                Write-AirwatchLog "Invalid device ID format: $id (SearchBy: $SearchBy)" -Level WARN
                if (-not $BatchMode) {
                    throw "Invalid device ID format: $id"
                }
            }
        }
        
        if ($validatedDevices.Count -eq 0) {
            throw "No valid device IDs provided"
        }
        
        # Get credentials if not provided
        if (-not $Credential) {
            $Credential = Get-AirwatchCredentials -Environment $Environment
        }
        
        Write-AirwatchLog "Starting device deletion process for $($validatedDevices.Count) devices" -Level INFO
    }
    
    process {
        foreach ($device in $validatedDevices) {
            if ($Force -or $PSCmdlet.ShouldProcess("Device $($device.DeviceId)", "Remove from WorkspaceONE UEM")) {
                try {
                    # Build secure API request
                    $apiResponse = Invoke-AirwatchApiRequest `
                        -Endpoint "/devices" `
                        -Method "DELETE" `
                        -SearchBy $device.SearchBy `
                        -DeviceId $device.DeviceId `
                        -Credential $Credential `
                        -Environment $Environment
                    
                    # Parse response
                    if ($apiResponse.Success) {
                        Write-AirwatchLog "Successfully removed device: $($device.DeviceId)" -Level SUCCESS
                        Write-Host "✅ Device removed: $($device.DeviceId)" -ForegroundColor Green
                        
                        # Log for compliance
                        Log-AirwatchComplianceEvent `
                            -Action "DEVICE_DELETION" `
                            -DeviceId $device.DeviceId `
                            -SearchBy $device.SearchBy `
                            -Success $true `
                            -Environment $Environment
                    } else {
                        Write-AirwatchLog "Failed to remove device: $($device.DeviceId) - $($apiResponse.ErrorMessage)" -Level ERROR
                        Write-Host "❌ Failed to remove device: $($device.DeviceId)" -ForegroundColor Red
                        
                        # Log failed attempt for security audit
                        Log-AirwatchComplianceEvent `
                            -Action "DEVICE_DELETION_ATTEMPT" `
                            -DeviceId $device.DeviceId `
                            -SearchBy $device.SearchBy `
                            -Success $false `
                            -Environment $Environment `
                            -ErrorDetails $apiResponse.ErrorMessage
                    }
                }
                catch {
                    Write-AirwatchLog "Exception during device deletion: $($_.Exception.Message)" -Level ERROR
                    Write-Host "❌ Exception: $($_.Exception.Message)" -ForegroundColor Red
                    
                    # Log exception for security audit
                    Log-AirwatchComplianceEvent `
                        -Action "DEVICE_DELETION_EXCEPTION" `
                        -DeviceId $device.DeviceId `
                        -SearchBy $device.SearchBy `
                        -Success $false `
                        -Environment $Environment `
                        -ErrorDetails $_.Exception.Message
                    
                    if (-not $BatchMode) {
                        throw
                    }
                }
            }
        }
    }
    
    end {
        Write-AirwatchLog "Device deletion process completed" -Level INFO
        
        # Clear credential cache for security
        $script:CredentialCache.Remove($Environment)
    }
}

# Device ID validation with comprehensive checks
function Test-AirwatchDeviceId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$DeviceId,
        
        [Parameter(Mandatory=$true)]
        [string]$SearchBy
    )
    
    # Remove whitespace and sanitize input
    $DeviceId = $DeviceId.Trim()
    
    # Define validation patterns
    $validationPatterns = @{
        "MacAddress" = '^[0-9A-Fa-f]{2}([:-]?[0-9A-Fa-f]{2}){5}$'
        "Udid" = '^[a-fA-F0-9]{40}$'
        "SerialNumber" = '^[A-Za-z0-9]{6,20}$'
        "ImeiNumber" = '^[0-9]{14,15}$'
    }
    
    # Check if pattern exists for the search type
    if (-not $validationPatterns.ContainsKey($SearchBy)) {
        Write-AirwatchLog "Invalid search type: $SearchBy" -Level ERROR
        return $false
    }
    
    # Validate against pattern
    $pattern = $validationPatterns[$SearchBy]
    if ($DeviceId -match $pattern) {
        return $true
    } else {
        Write-AirwatchLog "Device ID validation failed for: $DeviceId (Pattern: $pattern)" -Level DEBUG
        return $false
    }
}

# Secure API request handler
function Invoke-AirwatchApiRequest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$Endpoint,
        
        [Parameter(Mandatory=$true)]
        [ValidateSet("GET", "POST", "PUT", "DELETE")]
        [string]$Method,
        
        [Parameter(Mandatory=$true)]
        [string]$SearchBy,
        
        [Parameter(Mandatory=$true)]
        [string]$DeviceId,
        
        [Parameter(Mandatory=$true)]
        [pscredential]$Credential,
        
        [Parameter(Mandatory=$false)]
        [string]$Environment = "production"
    )
    
    try {
        # Get configuration for environment
        $config = Get-AirwatchConfiguration
        $envConfig = $config.Environments[$Environment]
        
        # Build API URL securely
        $baseUrl = $envConfig.ApiHost.TrimEnd('/')
        $apiUrl = "$baseUrl$Endpoint?searchby=$SearchBy&id=$([System.Web.HttpUtility]::UrlEncode($DeviceId))"
        
        Write-AirwatchLog "Making $Method request to: $apiUrl" -Level DEBUG
        
        # Get access token
        $token = Get-AirwatchAccessToken -Credential $Credential -Environment $Environment
        
        # Build secure headers
        $headers = @{
            'Accept' = 'application/json;version=2'
            'Authorization' = "Bearer $token"
            'aw-tenant-code' = $envConfig.ApiKey
            'Content-Type' = 'application/json'
            'User-Agent' = 'WorkspaceONE-UEM-Tools/2.0'
        }
        
        # Make API request with security headers
        $response = Invoke-RestMethod `
            -Uri $apiUrl `
            -Method $Method `
            -Headers $headers `
            -TimeoutSec 30 `
            -ErrorAction Stop
        
        # Parse successful response
        return @{
            Success = $true
            StatusCode = $response.StatusCode
            Content = $response.Content
        }
    }
    catch {
        # Parse error response
        $errorMessage = $_.Exception.Message
        
        try {
            if ($_.Exception.Response) {
                $statusCode = $_.Exception.Response.StatusCode
                $errorMessage = "HTTP $statusCode : $($_.Exception.Response.StatusDescription)"
            }
        }
        catch {
            # Keep original error message if response parsing fails
        }
        
        Write-AirwatchLog "API request failed: $errorMessage" -Level ERROR
        
        return @{
            Success = $false
            StatusCode = $statusCode
            ErrorMessage = $errorMessage
        }
    }
}

# Secure access token retrieval
function Get-AirwatchAccessToken {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [pscredential]$Credential,
        
        [Parameter(Mandatory=$false)]
        [string]$Environment = "production"
    )
    
    try {
        # Get configuration for environment
        $config = Get-AirwatchConfiguration
        $envConfig = $config.Environments[$Environment]
        
        # Build token request URL
        $tokenUrl = $envConfig.TokenUrl.TrimEnd('/')
        
        # Build request body
        $body = @{
            'client_id' = $envConfig.ClientId
            'client_secret' = $envConfig.ClientSecret
            'grant_type' = 'client_credentials'
        } | ConvertTo-Json
        
        # Make token request
        $response = Invoke-RestMethod `
            -Uri $tokenUrl `
            -Method POST `
            -Body $body `
            -ContentType 'application/x-www-form-urlencoded' `
            -TimeoutSec 30 `
            -ErrorAction Stop
        
        # Parse token response
        $tokenData = $response | ConvertFrom-Json
        
        if ($tokenData.access_token) {
            Write-AirwatchLog "Access token retrieved successfully" -Level DEBUG
            return $tokenData.access_token
        } else {
            throw "Failed to retrieve access token: $($response | ConvertTo-Json)"
        }
    }
    catch {
        Write-AirwatchLog "Token retrieval failed: $($_.Exception.Message)" -Level ERROR
        throw
    }
}

# Export module functions
Export-ModuleMember -Function @(
    'Initialize-AirwatchEnvironment',
    'Get-AirwatchCredentials', 
    'Remove-AirwatchDevice',
    'Test-AirwatchDeviceId',
    'Invoke-AirwatchApiRequest',
    'Get-AirwatchAccessToken'
)