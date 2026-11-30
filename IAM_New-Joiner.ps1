<#
.SYNOPSIS
    Mini Joiner (JML) Automation Script for Microsoft Entra ID.
    Creates a new user account and assigns them to a target security group.
#>

# --- 1. CONFIGURATION ---
$TenantId          = "Your_TENANT_ID"
$TenantDomain      = "//.onmicrosoft.com"
$TargetGroupName   = "SG"

# New Hire Details
$FirstName         = "Jordan"
$LastName          = "Taylor"
$DisplayName       = "$FirstName $LastName"
$MailNickname      = "JordanT"
$UserPrincipalName = "$MailNickname@$TenantDomain"
$Department        = "Security"
$JobTitle          = "IAM Engineer"
$TempPassword      = "TempPassword"

# --- 2. CONNECT TO MICROSOFT GRAPH ---
Write-Host "Connecting to Microsoft Graph..." -ForegroundColor Cyan
Connect-MgGraph -TenantId $TenantId -Scopes "User.ReadWrite.All", "Group.ReadWrite.All" -NoWelcome

# --- 3. CREATE THE NEW USER ---
Write-Host "Creating user account for $DisplayName ($UserPrincipalName)..." -ForegroundColor Cyan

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

    Write-Host "SUCCESS: Created user with ID: $($NewUser.Id)" -ForegroundColor Green
}
catch {
    Write-Error "Failed to create user: $_"
    exit
}

# --- 4. ASSIGN USER TO TARGET GROUP ---
Write-Host "Looking up group '$TargetGroupName'..." -ForegroundColor Cyan
$Group = Get-MgGroup -Filter "displayName eq '$TargetGroupName'"

if ($null -eq $Group) {
    Write-Warning "Group '$TargetGroupName' was not found. Skipping group assignment."
}
elseif ($Group.Count -gt 1) {
    Write-Warning "Multiple groups named '$TargetGroupName' found. Skipping assignment to avoid adding to the wrong group."
}
else {
    try {
        New-MgGroupMember -GroupId $Group.Id -DirectoryObjectId $NewUser.Id -ErrorAction Stop
        Write-Host "SUCCESS: Added $DisplayName to '$TargetGroupName'." -ForegroundColor Green
    }
    catch {
        Write-Error "Failed to add user to group: $_"
    }
}

# --- 5. SUMMARY OUTPUT ---
Write-Host "`n--- Onboarding Complete ---" -ForegroundColor Yellow
[PSCustomObject]@{
    DisplayName       = $NewUser.DisplayName
    UserPrincipalName = $NewUser.UserPrincipalName
    UserId            = $NewUser.Id
    AssignedGroup     = $TargetGroupName
}


