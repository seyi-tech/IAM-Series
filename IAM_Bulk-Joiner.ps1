<#
.SYNOPSIS
    Bulk Joiner (JML) Automation Script for Microsoft Entra ID.
    Reads new hires from a CSV file, creates their accounts, and assigns their security groups.
#>

# --- 1. CONFIGURATION ---
$TenantId     = "YOUR_ID"
$TenantDomain = "//.onmicrosoft.com"
$CsvPath      = ".\new_hires.csv"

# --- 2. CONNECT TO MICROSOFT GRAPH ---
Write-Host "Connecting to Microsoft Graph..." -ForegroundColor Cyan
Connect-MgGraph -TenantId $TenantId -Scopes "User.ReadWrite.All", "Group.ReadWrite.All" -NoWelcome

# --- 3. IMPORT CSV & PROCESS EACH NEW HIRE ---
if (-not (Test-Path $CsvPath)) {
    Write-Error "CSV file not found at $CsvPath"
    exit
}

$NewHires = Import-Csv -Path $CsvPath
$Results  = @()

foreach ($Hire in $NewHires) {
    $DisplayName       = "$($Hire.FirstName) $($Hire.LastName)"
    $UserPrincipalName = "$($Hire.MailNickname)@$TenantDomain"

    Write-Host "`nProcessing: $DisplayName ($UserPrincipalName)..." -ForegroundColor Cyan

    $PasswordProfile = @{
        Password                      = $Hire.TempPassword
        ForceChangePasswordNextSignIn = $true
    }

    try {
        # Create User
        $NewUser = New-MgUser `
            -AccountEnabled `
            -DisplayName $DisplayName `
            -GivenName $Hire.FirstName `
            -Surname $Hire.LastName `
            -MailNickname $Hire.MailNickname `
            -UserPrincipalName $UserPrincipalName `
            -Department $Hire.Department `
            -JobTitle $Hire.JobTitle `
            -PasswordProfile $PasswordProfile `
            -ErrorAction Stop

        Write-Host "  [+] Created user (ID: $($NewUser.Id))" -ForegroundColor Green

        # Look up & Assign Group
        $GroupStatus = "No group specified"
        if (-not [string]::IsNullOrWhiteSpace($Hire.GroupName)) {
            $Group = Get-MgGroup -Filter "displayName eq '$($Hire.GroupName)'"

            if ($null -eq $Group) {
                $GroupStatus = "Group '$($Hire.GroupName)' not found"
                Write-Warning "  [!] $GroupStatus"
            }
            elseif ($Group.Count -gt 1) {
                $GroupStatus = "Multiple groups named '$($Hire.GroupName)'"
                Write-Warning "  [!] $GroupStatus"
            }
            else {
                New-MgGroupMember -GroupId $Group.Id -DirectoryObjectId $NewUser.Id -ErrorAction Stop
                $GroupStatus = "Added to $($Hire.GroupName)"
                Write-Host "  [+] $GroupStatus" -ForegroundColor Green
            }
        }

        # Log Success
        $Results += [PSCustomObject]@{
            DisplayName       = $DisplayName
            UserPrincipalName = $UserPrincipalName
            Status            = "Created"
            GroupAssignment   = $GroupStatus
        }
    }
    catch {
        Write-Warning "  [X] Failed for $DisplayName : $_"
        $Results += [PSCustomObject]@{
            DisplayName       = $DisplayName
            UserPrincipalName = $UserPrincipalName
            Status            = "Failed: $($_.Exception.Message)"
            GroupAssignment   = "Skipped"
        }
    }
}

# --- 4. EXPORT AUDIT REPORT ---
Write-Host "`n--- Bulk Onboarding Summary ---" -ForegroundColor Yellow
$Results | Format-Table -AutoSize
$Results | Export-Csv -Path ".\Onboarding_Report.csv" -NoTypeInformation
Write-Host "Audit report saved to .\Onboarding_Report.csv" -ForegroundColor Cyan
