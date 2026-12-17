$ErrorActionPreference = "Stop"

$canonicalDir = "$env:USERPROFILE\.agents\skills"
$directDirs   = @(
    "$env:USERPROFILE\.copilot\skills",
    "$env:USERPROFILE\.claude\skills",
    "$env:USERPROFILE\.cursor\skills",
    "$env:USERPROFILE\.codex\skills"
)

# --- 1. Deduplicate Direct Installs (Keep ~/.agents/skills as single source of truth) ---
if (Test-Path $canonicalDir) {
    $globalSkills = Get-ChildItem -Path $canonicalDir -Directory | Select-Object -ExpandProperty Name

    foreach ($targetDir in $directDirs) {
        if (-not (Test-Path $targetDir)) { continue }

        Get-ChildItem -Path $targetDir -Directory | Where-Object {
            # Remove real copied directories that duplicate ~/.agents/skills (leave symlinks/junctions alone)
            ($globalSkills -contains $_.Name) -and (-not $_.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint))
        } | ForEach-Object {
            Write-Host "Removing duplicate direct install: $($_.FullName)" -ForegroundColor Yellow
            Remove-Item -Path $_.FullName -Recurse -Force
        }
    }
}

# --- 2. Install Missing Global Skills (Checks ~/.agents/skills) ---
function Test-SkillInstalled {
    param([string]$Pattern)
    if ((Test-Path $canonicalDir) -and (Get-ChildItem -Path $canonicalDir -Directory -Filter $Pattern -ErrorAction SilentlyContinue)) {
        return $true
    }
    return $false
}

$skillsToInstall = @(
    @{ Check = "*angular*";               Cmd = "npx skills@latest add angular/skills -g -y" },
    @{ Check = "*aspire*";                Cmd = "npx skills@latest add Aaronontheweb/dotnet-skills -g -y" },
    @{ Check = "*dotnet*";                Cmd = "npx skills@latest add dotnet/skills -g -y" },
    @{ Check = "*code-simplifier*";       Cmd = "npx skills@latest add anthropics/claude-plugins-official --skill code-simplifier--plugin -g -y" },
    @{ Check = "*webapp-testing*";        Cmd = "npx skills@latest add anthropics/skills --skill webapp-testing -g -y" },
    @{ Check = "*powershell*";            Cmd = "npx skills@latest add alexandair/powershell-skills -g -y" },
    @{ Check = "*azure*";                 Cmd = "npx skills@latest add microsoft/skills -g -y" },
    @{ Check = "*impeccable*";            Cmd = "npx skills@latest add pbakaus/impeccable -g -y" },
    @{ Check = "*grill-me*";              Cmd = "npx skills@latest add mattpocock/skills -g -y" },
    @{ Check = "*modern-web-guidance*";   Cmd = "npx skills@latest add GoogleChrome/modern-web-guidance --skill modern-web-guidance -g -y" },
    @{ Check = "*systematic-debugging*";  Cmd = "npx skills@latest add obra/superpowers -g -y" },
    @{ Check = "*web-design-guidelines*"; Cmd = "npx skills@latest add vercel-labs/agent-skills --skill web-design-guidelines -g -y" },
    @{ Check = "*security-audit*";        Cmd = "npx skills@latest add cloudflare/security-audit-skill --skill security-audit -g -y" },
    @{ Check = "*caveman*";               Cmd = "npx skills@latest add juliusbrussee/caveman --skill caveman -g -y" }
)

foreach ($item in $skillsToInstall) {
    if (-not (Test-SkillInstalled -Pattern $item.Check)) {
        Write-Host "Installing missing skill: $($item.Cmd)" -ForegroundColor Cyan
        Invoke-Expression $item.Cmd
    } else {
        Write-Host "Skipping (already installed): $($item.Check)" -ForegroundColor DarkGray
    }
}

# --- 3. Pre-cache MCP Binaries Globally Only If Missing ---
if (-not (Get-Command playwright-mcp -ErrorAction SilentlyContinue)) {
    Write-Host "Installing @playwright/mcp globally..." -ForegroundColor Cyan
    npm install -g @playwright/mcp@latest
} else {
    Write-Host "Skipping (already installed): playwright-mcp" -ForegroundColor DarkGray
}

if (-not (Get-Command Azure.Bicep.McpServer -ErrorAction SilentlyContinue)) {
    Write-Host "Installing Azure.Bicep.McpServer globally..." -ForegroundColor Cyan
    dotnet tool install -g Azure.Bicep.McpServer
} else {
    Write-Host "Skipping (already installed): Azure.Bicep.McpServer" -ForegroundColor DarkGray
}

# --- 4. Context7 Setup (Only runs if not already in VS Code or VS mcp.json) ---
$vsCodeMcpPath = "$env:APPDATA\Code\User\mcp.json"
$vsMcpPath = "$env:USERPROFILE\.mcp.json"

$hasCtx7 = ((Test-Path $vsCodeMcpPath) -and ((Get-Content $vsCodeMcpPath -Raw) -match "context7")) -or
           ((Test-Path $vsMcpPath) -and ((Get-Content $vsMcpPath -Raw) -match "context7"))

if (-not $hasCtx7) {
    Write-Host "Running Context7 setup..." -ForegroundColor Cyan
    npx ctx7@latest setup
} else {
    Write-Host "Skipping (already configured): Context7" -ForegroundColor DarkGray
}

# --- 5. Wire Local MCP Binaries to VS Code (Direct binaries = zero startup install checks) ---
if (Get-Command code -ErrorAction SilentlyContinue) {
    $vsCodeContent = if (Test-Path $vsCodeMcpPath) { Get-Content $vsCodeMcpPath -Raw } else { "" }

    if ($vsCodeContent -notmatch '"playwright"') {
        $pwJson = (@{ name = "playwright"; command = "playwright-mcp"; args = @() } | ConvertTo-Json -Compress) -replace '"', '\"'
        code --add-mcp $pwJson
    }
    if ($vsCodeContent -notmatch '"bicep"') {
        $bicepJson = (@{ name = "bicep"; command = "Azure.Bicep.McpServer"; args = @() } | ConvertTo-Json -Compress) -replace '"', '\"'
        code --add-mcp $bicepJson
    }
}

# --- 6. Wire Local MCP Binaries to Visual Studio 2026 (%USERPROFILE%\.mcp.json) ---
$vsConfig = if (Test-Path $vsMcpPath) {
    Get-Content $vsMcpPath -Raw | ConvertFrom-Json -AsHashtable
} else {
    @{ servers = @{} }
}

if (-not $vsConfig.ContainsKey("servers")) { $vsConfig["servers"] = @{} }

$updatedVs = $false
if (-not $vsConfig.servers.ContainsKey("playwright")) {
    $vsConfig.servers["playwright"] = @{ type = "stdio"; command = "playwright-mcp"; args = @() }
    $updatedVs = $true
}
if (-not $vsConfig.servers.ContainsKey("bicep")) {
    $vsConfig.servers["bicep"] = @{ type = "stdio"; command = "Azure.Bicep.McpServer"; args = @() }
    $updatedVs = $true
}

if ($updatedVs -or -not (Test-Path $vsMcpPath)) {
    $vsConfig | ConvertTo-Json -Depth 10 | Set-Content $vsMcpPath -Encoding UTF8
    Write-Host "Updated Visual Studio global .mcp.json" -ForegroundColor Green
}

# --- Install & Wire Destructive Command Guard (dcg) ---
if (-not (Get-Command dcg -ErrorAction SilentlyContinue)) {
    Write-Host "Installing Destructive Command Guard (dcg)..." -ForegroundColor Cyan
    $dcgInstaller = Join-Path $env:TEMP "dcg-install.ps1"
    irm "https://raw.githubusercontent.com/Dicklesworthstone/destructive_command_guard/main/install.ps1" -OutFile $dcgInstaller
    & $dcgInstaller -EasyMode -Verify
    Remove-Item $dcgInstaller -Force -ErrorAction SilentlyContinue
} else {
    Write-Host "Skipping (already installed): dcg" -ForegroundColor DarkGray
}

$ErrorActionPreference = "Continue"
npx skills check
$ErrorActionPreference = "Stop"

Write-Host "Done! All skills and MCP servers are verified." -ForegroundColor Green
