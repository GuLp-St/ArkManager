$ErrorActionPreference = 'Stop'

$rules = @(
    @{
        DisplayName = 'ARK Server - Game UDP (7777-7778)'
        Protocol    = 'UDP'
        LocalPort   = '7777-7778'
    },
    @{
        DisplayName = 'ARK Server - Steam Query UDP (27015)'
        Protocol    = 'UDP'
        LocalPort   = '27015'
    },
    @{
        DisplayName = 'ARK Server - RCON TCP (27020)'
        Protocol    = 'TCP'
        LocalPort   = '27020'
    },
    @{
        DisplayName = 'ARK Server - Tailscale Direct UDP (41641)'
        Protocol    = 'UDP'
        LocalPort   = '41641'
    }
)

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

