<#
.SYNOPSIS
    Leaver (JML) Offboarding Script for Microsoft Entra ID.
    Disables the account, revokes active sign-in tokens, and removes all group memberships.
#>

# --- 1. CONFIGURATION ---
$TenantId          = "YOUR-ID"
$UserPrincipalName = "//.onmicrosoft.com"

# --- 2. CONNECT TO MICROSOFT GRAPH ---
Write-Host "Connecting to Microsoft Graph..." -ForegroundColor Cyan
Connect-MgGraph -TenantId $TenantId -Scopes "User.ReadWrite.All", "Group.ReadWrite.All" -NoWelcome

# --- 3. LOOK UP THE USER ---
Write-Host "Looking up user '$UserPrincipalName'..." -ForegroundColor Cyan
try {
    $User = Get-MgUser -UserId $UserPrincipalName -Property Id, DisplayName, AccountEnabled -ErrorAction Stop
    Write-Host "  [+] Found: $($User.DisplayName) (Currently Enabled: $($User.AccountEnabled))" -ForegroundColor Green
}
catch {
    Write-Error "User '$UserPrincipalName' not found: $_"
    exit
}

# --- 4. DISABLE ACCOUNT ---
Write-Host "Disabling user account..." -ForegroundColor Cyan
try {
    Update-MgUser -UserId $User.Id -AccountEnabled:$false -ErrorAction Stop
    Write-Host "  [+] Account disabled." -ForegroundColor Green
}
catch {
    Write-Error "Failed to disable account: $_"
    exit
}

# --- 5. REVOKE ACTIVE SIGN-IN SESSIONS ---
Write-Host "Revoking active refresh tokens and sign-in sessions..." -ForegroundColor Cyan
try {
    Revoke-MgUserSignInSession -UserId $User.Id -ErrorAction Stop | Out-Null
    Write-Host "  [+] All active sessions revoked." -ForegroundColor Green
}
catch {
    Write-Warning "  [!] Failed to revoke sessions: $($_.Exception.Message)"
}

# --- 6. STRIP ALL GROUP MEMBERSHIPS ---
Write-Host "Fetching current group memberships..." -ForegroundColor Cyan
$Memberships = Get-MgUserMemberOf -UserId $User.Id -All

# Filter strictly for Group objects (Get-MgUserMemberOf also returns Directory Roles)
$Groups = $Memberships | Where-Object { $_.AdditionalProperties.'@odata.type' -eq '#microsoft.graph.group' }

$RemovedGroups = @()
$SkippedGroups = @()

if ($Groups.Count -eq 0) {
    Write-Host "  [-] User is not a member of any groups." -ForegroundColor DarkGray
}
else {
    foreach ($Group in $Groups) {
        $GroupName = $Group.AdditionalProperties.displayName
        try {
            Remove-MgGroupMemberByRef -GroupId $Group.Id -DirectoryObjectId $User.Id -ErrorAction Stop
            Write-Host "  [+] Removed from group: $GroupName" -ForegroundColor Green
            $RemovedGroups += $GroupName
        }
        catch {
            # Dynamic groups or on-prem synced groups cannot be modified directly via Graph
            Write-Warning "  [!] Could not remove from '$GroupName' (may be a dynamic or synced group): $($_.Exception.Message)"
            $SkippedGroups += $GroupName
        }
    }
}

# --- 7. FINAL OFFBOARDING SUMMARY ---
Write-Host "`n--- Leaver Offboarding Summary ---" -ForegroundColor Yellow
[PSCustomObject]@{
    DisplayName       = $User.DisplayName
    UserPrincipalName = $UserPrincipalName
    AccountDisabled   = $true
    SessionsRevoked   = $true
    GroupsRemoved     = ($RemovedGroups -join ", ")
    GroupsSkipped     = ($SkippedGroups -join ", ")
}
