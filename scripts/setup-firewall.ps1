param(
    [int]$GamePort = 0,
    [int]$QueryPort = 0,
    [int]$RconPort = 0,
    [bool]$EnableRcon = $true,
    [switch]$IncludeTailscale
)

$ErrorActionPreference = 'Stop'

$rules = [System.Collections.Generic.List[hashtable]]::new()
$seenNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

function Add-RuleUnique {
    param(
        [string]$DisplayName,
        [string]$Protocol,
        [string]$LocalPort
    )
    if ($seenNames.Contains($DisplayName)) { return }
    [void]$seenNames.Add($DisplayName)
    $rules.Add(@{
        DisplayName = $DisplayName
        Protocol    = $Protocol
        LocalPort   = $LocalPort
    })
}

$customMode = ($GamePort -gt 0 -or $QueryPort -gt 0 -or $RconPort -gt 0)
if ($customMode) {
    if ($GamePort -gt 0) {
        $g2 = $GamePort + 1
        Add-RuleUnique -DisplayName "ARK Server - Game UDP ($GamePort-$g2)" -Protocol 'UDP' -LocalPort "$GamePort-$g2"
    }
    if ($QueryPort -gt 0) {
        Add-RuleUnique -DisplayName "ARK Server - Steam Query UDP ($QueryPort)" -Protocol 'UDP' -LocalPort "$QueryPort"
    }
    if ($EnableRcon -and $RconPort -gt 0) {
        Add-RuleUnique -DisplayName "ARK Server - RCON TCP ($RconPort)" -Protocol 'TCP' -LocalPort "$RconPort"
    }
    if ($IncludeTailscale) {
        Add-RuleUnique -DisplayName 'ARK Server - Tailscale Direct UDP (41641)' -Protocol 'UDP' -LocalPort '41641'
    }
}
else {
    Add-RuleUnique -DisplayName 'ARK Server - Game UDP (7777-7778)' -Protocol 'UDP' -LocalPort '7777-7778'
    Add-RuleUnique -DisplayName 'ARK Server - Steam Query UDP (27015)' -Protocol 'UDP' -LocalPort '27015'
    Add-RuleUnique -DisplayName 'ARK Server - RCON TCP (27020)' -Protocol 'TCP' -LocalPort '27020'
    Add-RuleUnique -DisplayName 'ARK Server - Tailscale Direct UDP (41641)' -Protocol 'UDP' -LocalPort '41641'

    # Also auto-add firewall rules for any custom/multi-server profile ports
    $rootDir = Split-Path -Parent $PSScriptRoot
    $profilesDir = Join-Path $rootDir 'profiles'
    if (Test-Path -LiteralPath $profilesDir) {
        foreach ($pd in @(Get-ChildItem -LiteralPath $profilesDir -Directory -ErrorAction SilentlyContinue)) {
            $cb = Join-Path $pd.FullName 'config.bat'
            if (-not (Test-Path -LiteralPath $cb)) { continue }
            $map = @{}
            try {
                $raw = [System.IO.File]::ReadAllText($cb, [System.Text.Encoding]::UTF8)
                foreach ($line in ($raw -split "\r?\n")) {
                    if ($line -match '^\s*set\s+"([^"=]+)=(.*)"\s*$') {
                        $map[$Matches[1].Trim()] = $Matches[2]
                    }
                }
            } catch { continue }
            if ($map['GAME_PORT'] -match '^\d+$') {
                $gp = [int]$map['GAME_PORT']; $gp2 = $gp + 1
                Add-RuleUnique -DisplayName "ARK Server - Game UDP ($gp-$gp2)" -Protocol 'UDP' -LocalPort "$gp-$gp2"
            }
            if ($map['QUERY_PORT'] -match '^\d+$') {
                $qp = [int]$map['QUERY_PORT']
                Add-RuleUnique -DisplayName "ARK Server - Steam Query UDP ($qp)" -Protocol 'UDP' -LocalPort "$qp"
            }
            if ($map['ENABLE_RCON'] -ine 'false' -and $map['RCON_PORT'] -match '^\d+$') {
                $rp = [int]$map['RCON_PORT']
                Add-RuleUnique -DisplayName "ARK Server - RCON TCP ($rp)" -Protocol 'TCP' -LocalPort "$rp"
            }
        }
    }
}

foreach ($rule in $rules) {
    $existing = Get-NetFirewallRule -DisplayName $rule.DisplayName -ErrorAction SilentlyContinue
    if ($existing) {
        Remove-NetFirewallRule -DisplayName $rule.DisplayName
    }

    New-NetFirewallRule `
        -DisplayName $rule.DisplayName `
        -Direction Inbound `
        -Action Allow `
        -Protocol $rule.Protocol `
        -LocalPort $rule.LocalPort `
        -Profile Any `
        -Enabled True | Out-Null
}

Get-NetFirewallRule -DisplayName 'ARK Server*' |
    Sort-Object DisplayName |
    Select-Object DisplayName, Enabled, Direction, Action, Profile,
        @{N='Protocol';E={($_ | Get-NetFirewallPortFilter).Protocol}},
        @{N='LocalPort';E={($_ | Get-NetFirewallPortFilter).LocalPort}} |
    Format-Table -AutoSize

