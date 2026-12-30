<#
.SYNOPSIS
  Creates lab users from a CSV and adds each to a department group.
.DESCRIPTION
  CSV columns: FirstName, LastName, Department, Title.
  Usernames are first initial + last name (Ava Nguyen = anguyen).
  Existing usernames are skipped.
.EXAMPLE
  .\New-LabUsers.ps1 -CsvPath .\users.csv -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$CsvPath,
    [string]$UserOU = 'OU=Users,OU=LAB,DC=lab,DC=internal'
)

Import-Module ActiveDirectory
$password = Read-Host 'Temporary password' -AsSecureString

foreach ($u in Import-Csv $CsvPath) {
    $sam = ($u.FirstName.Substring(0,1) + $u.LastName).ToLower()
    if (Get-ADUser -Filter "SamAccountName -eq '$sam'") {
        Write-Warning "$sam already exists, skipping"
        continue
    }
    if (-not $PSCmdlet.ShouldProcess($sam, 'Create user')) { continue }

    $params = @{
        Name                  = "$($u.FirstName) $($u.LastName)"
        GivenName             = $u.FirstName
        Surname               = $u.LastName
        SamAccountName        = $sam
        UserPrincipalName     = "$sam@lab.internal"
        Department            = $u.Department
        Title                 = $u.Title
        Path                  = $UserOU
        AccountPassword       = $password
        Enabled               = $true
        ChangePasswordAtLogon = $true
        ErrorAction           = 'Stop'
    }
    try {
        New-ADUser @params
        Add-ADGroupMember -Identity "GRP-$($u.Department)" -Members $sam -ErrorAction Stop
        Write-Output "Created $sam"
    }
    catch { Write-Warning "$sam failed: $_" }
}