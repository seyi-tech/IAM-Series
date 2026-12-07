<#
.SYNOPSIS
    Mover (JML) Automation Script for Microsoft Entra ID.
    Updates a user's Department/Job Title, removes old group access, and assigns new group access.
#>

# --- 1. CONFIGURATION ---
$TenantId          = "YOUR_ID"
$UserPrincipalName = "//.onmicrosoft.com"

# Updated Role Details
$NewDepartment     = "IT"
$NewJobTitle       = "Cloud Security Engineer"

# Group Swap Details
$OldGroupName      = "Security"
$NewGroupName      = "IT-Admins"   # Make sure this group exists, or swap with another test group

# --- 2. CONNECT TO MICROSOFT GRAPH ---
Write-Host "Connecting to Microsoft Graph..." -ForegroundColor Cyan
Connect-MgGraph -TenantId $TenantId -Scopes "User.ReadWrite.All", "Group.ReadWrite.All" -NoWelcome

# --- 3. LOOK UP THE USER ---
Write-Host "Looking up user '$UserPrincipalName'..." -ForegroundColor Cyan
try {
    $User = Get-MgUser -UserId $UserPrincipalName -Property Id, DisplayName, Department, JobTitle -ErrorAction Stop
    Write-Host "  [+] Found: $($User.DisplayName) (Current Dept: $($User.Department) | Title: $($User.JobTitle))" -ForegroundColor Green
}
catch {
    Write-Error "User '$UserPrincipalName' not found: $_"
    exit
}

# --- 4. UPDATE USER ATTRIBUTES ---
Write-Host "Updating department to '$NewDepartment' and title to '$NewJobTitle'..." -ForegroundColor Cyan
try {
    Update-MgUser `
        -UserId $User.Id `
        -Department $NewDepartment `
        -JobTitle $NewJobTitle `
        -ErrorAction Stop

    Write-Host "  [+] User profile updated." -ForegroundColor Green
}
catch {
    Write-Error "Failed to update user profile: $_"
    exit
}

# --- 5. REMOVE FROM OLD GROUP ---
if (-not [string]::IsNullOrWhiteSpace($OldGroupName)) {
    Write-Host "Removing user from old group '$OldGroupName'..." -ForegroundColor Cyan
    $OldGroup = Get-MgGroup -Filter "displayName eq '$OldGroupName'"

    if ($null -eq $OldGroup) {
        Write-Warning "  [!] Old group '$OldGroupName' not found. Skipping removal."
    }
    elseif ($OldGroup.Count -gt 1) {
        Write-Warning "  [!] Multiple groups named '$OldGroupName' found. Skipping removal for safety."
    }
    else {
        try {
            Remove-MgGroupMemberByRef -GroupId $OldGroup.Id -DirectoryObjectId $User.Id -ErrorAction Stop
            Write-Host "  [+] Removed from '$OldGroupName'." -ForegroundColor Green
        }
        catch {
            Write-Warning "  [!] Could not remove from '$OldGroupName' (user may not be a member): $($_.Exception.Message)"
        }
    }
}

# --- 6. ADD TO NEW GROUP ---
if (-not [string]::IsNullOrWhiteSpace($NewGroupName)) {
    Write-Host "Adding user to new group '$NewGroupName'..." -ForegroundColor Cyan
    $NewGroup = Get-MgGroup -Filter "displayName eq '$NewGroupName'"

    if ($null -eq $NewGroup) {
        Write-Warning "  [!] New group '$NewGroupName' not found. Skipping assignment."
    }
    elseif ($NewGroup.Count -gt 1) {
        Write-Warning "  [!] Multiple groups named '$NewGroupName' found. Skipping assignment for safety."
    }
    else {
        try {
            New-MgGroupMember -GroupId $NewGroup.Id -DirectoryObjectId $User.Id -ErrorAction Stop
            Write-Host "  [+] Added to '$NewGroupName'." -ForegroundColor Green
        }
        catch {
            Write-Warning "  [!] Could not add to '$NewGroupName' (user may already be a member): $($_.Exception.Message)"
        }
    }
}

# --- 7. VERIFY FINAL STATE ---
Write-Host "`n--- Mover Summary ---" -ForegroundColor Yellow
$UpdatedUser = Get-MgUser -UserId $User.Id -Property DisplayName, UserPrincipalName, Department, JobTitle
[PSCustomObject]@{
    DisplayName       = $UpdatedUser.DisplayName
    UserPrincipalName = $UpdatedUser.UserPrincipalName
    NewDepartment     = $UpdatedUser.Department
    NewJobTitle       = $UpdatedUser.JobTitle
    RemovedFrom       = $OldGroupName
    AddedTo           = $NewGroupName
}
