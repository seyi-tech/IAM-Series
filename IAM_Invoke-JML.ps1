<#
.SYNOPSIS
    Interactive Joiner-Mover-Leaver (JML) IAM Lifecycle Tool for Microsoft Entra ID.
#>

# --- 1. CONFIGURATION ---
$TenantId     = "YOUR-ID"
$TenantDomain = "//.onmicrosoft.com"
$AuditLogPath = ".\JML_Audit_Log.csv"

# --- 2. AUDIT LOGGING HELPER ---
function Write-AuditLog {
    param (
        [string]$Action,
        [string]$TargetUser,
        [string]$Details,
        [string]$Status
    )
    [PSCustomObject]@{
        Timestamp  = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        Action     = $Action
        TargetUser = $TargetUser
        Details    = $Details
        Status     = $Status
    } | Export-Csv -Path $AuditLogPath -Append -NoTypeInformation
}

# --- 3. JOINER FUNCTION ---
function Invoke-Joiner {
    Write-Host "`n=== [1] JOINER: ONBOARD NEW USER ===" -ForegroundColor Cyan
    $FirstName    = Read-Host "First Name"
    $LastName     = Read-Host "Last Name"
    $MailNickname = Read-Host "Username / MailNickname (e.g. jdoe)"
    $Department   = Read-Host "Department"
    $JobTitle     = Read-Host "Job Title"
    $GroupName    = Read-Host "Initial Security Group (leave blank to skip)"
    $TempPassword = Read-Host "Temporary Password"

    $DisplayName       = "$FirstName $LastName"
    $UserPrincipalName = "$MailNickname@$TenantDomain"

    $PasswordProfile = @{
        Password                      = $TempPassword
        ForceChangePasswordNextSignIn = $true
    }

    try {
        $NewUser = New-MgUser `
            -AccountEnabled `
            -DisplayName $DisplayName `
            -GivenName $FirstName `
            -Surname $LastName `
            -MailNickname $MailNickname `
            -UserPrincipalName $UserPrincipalName `
            -Department $Department `
            -JobTitle $JobTitle `
            -PasswordProfile $PasswordProfile `
            -ErrorAction Stop

        Write-Host "[+] Created user: $DisplayName ($UserPrincipalName)" -ForegroundColor Green
        $LogDetails = "Dept: $Department | Title: $JobTitle"

        if (-not [string]::IsNullOrWhiteSpace($GroupName)) {
            $Group = Get-MgGroup -Filter "displayName eq '$GroupName'"
            if ($null -ne $Group -and $Group.Count -eq 1) {
                New-MgGroupMember -GroupId $Group.Id -DirectoryObjectId $NewUser.Id -ErrorAction Stop
                Write-Host "[+] Added to group: $GroupName" -ForegroundColor Green
                $LogDetails += " | Group: $GroupName"
            }
            else {
                Write-Warning "[!] Group '$GroupName' not found or ambiguous. Skipped group assignment."
                $LogDetails += " | Group Skipped: $GroupName"
            }
        }

        Write-AuditLog -Action "Joiner" -TargetUser $UserPrincipalName -Details $LogDetails -Status "Success"
    }
    catch {
        Write-Error "[X] Onboarding failed: $($_.Exception.Message)"
        Write-AuditLog -Action "Joiner" -TargetUser $UserPrincipalName -Details $_.Exception.Message -Status "Failed"
    }
}

# --- 4. MOVER FUNCTION ---
function Invoke-Mover {
    Write-Host "`n=== [2] MOVER: ROLE & ACCESS CHANGE ===" -ForegroundColor Cyan
    $UserPrincipalName = Read-Host "User Principal Name (e.g. jdoe@$TenantDomain)"

    try {
        $User = Get-MgUser -UserId $UserPrincipalName -Property Id, DisplayName, Department, JobTitle -ErrorAction Stop
        Write-Host "Found: $($User.DisplayName) (Current Dept: $($User.Department) | Title: $($User.JobTitle))" -ForegroundColor DarkGray
    }
    catch {
        Write-Error "[X] User not found: $UserPrincipalName"
        return
    }

    $NewDepartment = Read-Host "New Department (leave blank to keep current)"
    $NewJobTitle   = Read-Host "New Job Title (leave blank to keep current)"
    $OldGroupName  = Read-Host "Old Security Group to REMOVE (leave blank to skip)"
    $NewGroupName  = Read-Host "New Security Group to ADD (leave blank to skip)"

    try {
        $UpdateParams = @{ UserId = $User.Id; ErrorAction = "Stop" }
        if (-not [string]::IsNullOrWhiteSpace($NewDepartment)) { $UpdateParams["Department"] = $NewDepartment }
        if (-not [string]::IsNullOrWhiteSpace($NewJobTitle))   { $UpdateParams["JobTitle"]   = $NewJobTitle }

        if ($UpdateParams.Count -gt 2) {
            Update-MgUser @UpdateParams
            Write-Host "[+] Updated user profile attributes." -ForegroundColor Green
        }

        if (-not [string]::IsNullOrWhiteSpace($OldGroupName)) {
            $OldGroup = Get-MgGroup -Filter "displayName eq '$OldGroupName'"
            if ($null -ne $OldGroup -and $OldGroup.Count -eq 1) {
                Remove-MgGroupMemberByRef -GroupId $OldGroup.Id -DirectoryObjectId $User.Id -ErrorAction Stop
                Write-Host "[+] Removed from old group: $OldGroupName" -ForegroundColor Green
            }
            else {
                Write-Warning "[!] Old group '$OldGroupName' not found or ambiguous."
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($NewGroupName)) {
            $NewGroup = Get-MgGroup -Filter "displayName eq '$NewGroupName'"
            if ($null -ne $NewGroup -and $NewGroup.Count -eq 1) {
                New-MgGroupMember -GroupId $NewGroup.Id -DirectoryObjectId $User.Id -ErrorAction Stop
                Write-Host "[+] Added to new group: $NewGroupName" -ForegroundColor Green
            }
            else {
                Write-Warning "[!] New group '$NewGroupName' not found or ambiguous."
            }
        }

        $Details = "Dept: $NewDepartment | Title: $NewJobTitle | -$OldGroupName / +$NewGroupName"
        Write-AuditLog -Action "Mover" -TargetUser $UserPrincipalName -Details $Details -Status "Success"
    }
    catch {
        Write-Error "[X] Mover update failed: $($_.Exception.Message)"
        Write-AuditLog -Action "Mover" -TargetUser $UserPrincipalName -Details $_.Exception.Message -Status "Failed"
    }
}

# --- 5. LEAVER FUNCTION ---
function Invoke-Leaver {
    Write-Host "`n=== [3] LEAVER: OFFBOARD USER ===" -ForegroundColor Cyan
    $UserPrincipalName = Read-Host "User Principal Name to offboard (e.g. jdoe@$TenantDomain)"

    try {
        $User = Get-MgUser -UserId $UserPrincipalName -Property Id, DisplayName, AccountEnabled -ErrorAction Stop
    }
    catch {
        Write-Error "[X] User not found: $UserPrincipalName"
        return
    }

    $Confirm = Read-Host "Are you sure you want to disable $($User.DisplayName), revoke sessions, and strip all groups? (Y/N)"
    if ($Confirm -notin @("Y", "y")) {
        Write-Host "Offboarding cancelled." -ForegroundColor Yellow
        return
    }

    try {
        # Disable & Revoke
        Update-MgUser -UserId $User.Id -AccountEnabled:$false -ErrorAction Stop
        Write-Host "[+] Account disabled." -ForegroundColor Green

        Revoke-MgUserSignInSession -UserId $User.Id -ErrorAction Stop | Out-Null
        Write-Host "[+] Active sign-in sessions revoked." -ForegroundColor Green

        # Strip Groups
        $Memberships = Get-MgUserMemberOf -UserId $User.Id -All
        $Groups = $Memberships | Where-Object { $_.AdditionalProperties.'@odata.type' -eq '#microsoft.graph.group' }
        $RemovedList = @()

        foreach ($Group in $Groups) {
            $GName = $Group.AdditionalProperties.displayName
            try {
                Remove-MgGroupMemberByRef -GroupId $Group.Id -DirectoryObjectId $User.Id -ErrorAction Stop
                Write-Host "[+] Removed from group: $GName" -ForegroundColor Green
                $RemovedList += $GName
            }
            catch {
                Write-Warning "[!] Skipped group '$GName' (dynamic or synced)."
            }
        }

        $Details = "Disabled, sessions revoked, removed from: $($RemovedList -join ', ')"
        Write-AuditLog -Action "Leaver" -TargetUser $UserPrincipalName -Details $Details -Status "Success"
    }
    catch {
        Write-Error "[X] Offboarding failed: $($_.Exception.Message)"
        Write-AuditLog -Action "Leaver" -TargetUser $UserPrincipalName -Details $_.Exception.Message -Status "Failed"
    }
}

# --- 6. MAIN EXECUTION LOOP ---
Write-Host "Initializing IAM Lifecycle Console..." -ForegroundColor Cyan
Connect-MgGraph -TenantId $TenantId -Scopes "User.ReadWrite.All", "Group.ReadWrite.All" -NoWelcome

do {
    Write-Host "`n==========================================" -ForegroundColor Yellow
    Write-Host "   ENTRA ID IAM LIFECYCLE TOOL (JML)      " -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Yellow
    Write-Host "1. Joiner (Onboard New User)"
    Write-Host "2. Mover  (Update Role & Swap Groups)"
    Write-Host "3. Leaver (Disable, Revoke & Strip Groups)"
    Write-Host "4. View Recent Audit Log"
    Write-Host "Q. Quit & Disconnect"
    Write-Host "==========================================" -ForegroundColor Yellow

    $Choice = Read-Host "Select an option"

    switch ($Choice) {
        "1" { Invoke-Joiner }
        "2" { Invoke-Mover }
        "3" { Invoke-Leaver }
        "4" {
            if (Test-Path $AuditLogPath) {
                Import-Csv $AuditLogPath | Format-Table -AutoSize
            } else {
                Write-Host "No audit log entries recorded yet." -ForegroundColor DarkGray
            }
        }
        "Q" { break }
        "q" { break }
        Default { Write-Warning "Invalid selection. Please choose 1, 2, 3, 4, or Q." }
    }
} while ($Choice -notin @("Q", "q"))

Disconnect-MgGraph | Out-Null
Write-Host "Disconnected from Microsoft Graph. Goodbye!" -ForegroundColor Cyan
