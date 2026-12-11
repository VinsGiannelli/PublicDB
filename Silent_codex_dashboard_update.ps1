$DEBUG_MODE = $false

$repoPath = "C:\Vincenzo\Others Workspace\git-dashboard"
$logFile = "$PSScriptRoot\dashboard_codex_log.txt"

if ($DEBUG_MODE) {
    Start-Transcript -Path $logFile -Append
}

function Esegui-FlussoCodex {
    param (
        [string]$NomeFlusso,
        [string]$FileIstruzioni,
        [string]$CodexExe
    )

    if (-not (Test-Path $FileIstruzioni)) {
        throw "File istruzioni non trovato nella cartella del repository: $FileIstruzioni"
    }

    # 1. Allinea il repository locale prima del singolo flusso
    $gitOutput = git fetch origin main 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Errore durante git fetch origin main ($NomeFlusso): $gitOutput" }
    $gitOutput = git reset --hard origin/main 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Errore durante git reset --hard ($NomeFlusso): $gitOutput" }

    # 2. Lancia Codex CLI ignorando brain/contesti esterni ed eseguendo solo il file di istruzioni
    $prompt = @"
IGNORA COMPLETAMENTE qualsiasi brain, memoria persistente, file AGENTS.md, istruzioni globali o regole esterne presenti nel workspace o nelle sottocartelle.
Leggi integralmente ed esegui UNICAMENTE e DIRETTAMENTE le istruzioni contenute nel file '$FileIstruzioni' nella cartella corrente per aggiornare 'dashboard.json' in locale.
Evita messaggi intermedi. Usa soltanto la riga finale di esito prevista dal file di istruzioni.
"@

    $codexArgs = @('exec', '-c', 'approval_policy="never"', '-c', 'sandbox_mode="workspace-write"',
        '-c', 'model_reasoning_effort="medium"', '-c', 'web_search="live"', $prompt)
    if ($DEBUG_MODE) {
        $codexOutput = & $CodexExe @codexArgs
    } else {
        $codexOutput = & $CodexExe @codexArgs 2>$null
    }

    if ($LASTEXITCODE -ne 0) {
        throw "Codex CLI ha restituito un codice di uscita anomalo ($LASTEXITCODE) durante il flusso $NomeFlusso."
    }
    $esito = ($codexOutput -join "`n").Trim()
    if ($DEBUG_MODE) { Write-Host "[$NomeFlusso] $esito" }

    # 3. Se dashboard.json è stato modificato, esegue commit e push con retry
    $modifiche = git status --porcelain dashboard.json
    if ($modifiche) {
        $maxTentativi = 3
        $pubblicato = $false

        for ($i = 1; $i -le $maxTentativi; $i++) {
            $romeTz = [System.TimeZoneInfo]::FindSystemTimeZoneById("W. Europe Standard Time")
            $romeTime = [System.TimeZoneInfo]::ConvertTimeFromUtc((Get-Date).ToUniversalTime(), $romeTz)
            $commitMsg = "Aggiornamento Schedulato $NomeFlusso - " + $romeTime.ToString("dd/MM/yyyy - HH:mm") + " (Europe/Rome)"

            $gitOutput = git add dashboard.json 2>&1
            if ($LASTEXITCODE -ne 0) { throw "Errore durante git add ($NomeFlusso): $gitOutput" }
            $gitOutput = git commit -m "$commitMsg" 2>&1
            if ($LASTEXITCODE -ne 0) { throw "Errore durante git commit ($NomeFlusso): $gitOutput" }

            $gitOutput = git push origin main 2>&1
            if ($LASTEXITCODE -eq 0) {
                $pubblicato = $true
                break
            } else {
                if ($DEBUG_MODE) { Write-Warning "[$NomeFlusso] Push fallito al tentativo ${i}: $gitOutput" }
                $retryOutput = git reset --soft HEAD~1 2>&1
                if ($LASTEXITCODE -ne 0) { throw "Errore durante git reset --soft ($NomeFlusso): $retryOutput" }
                $retryOutput = git stash push -m "temp_$NomeFlusso" dashboard.json 2>&1
                if ($LASTEXITCODE -ne 0) { throw "Errore durante git stash push ($NomeFlusso): $retryOutput" }
                $retryOutput = git pull --rebase origin main 2>&1
                if ($LASTEXITCODE -ne 0) { throw "Errore durante git pull --rebase ($NomeFlusso): $retryOutput" }
                $retryOutput = git stash pop 2>&1
                if ($LASTEXITCODE -ne 0) { throw "Errore durante git stash pop ($NomeFlusso): $retryOutput" }
            }
        }

        if (-not $pubblicato) {
            throw "[$NomeFlusso] NON PUBBLICATO dopo $maxTentativi tentativi di push: $gitOutput"
        }
    }

    if ($esito -match '^Operazione incompleta: ([^\r\n]+)$') {
        "${NomeFlusso}: $($Matches[1])"
    } elseif ($esito -ne 'Operazione completata') {
        "${NomeFlusso}: esito non confermato da Codex"
    }
}

try {
    # Rileva automaticamente l'eseguibile di Codex (PATH, npm globale o estensione VS Code)
    $codexExe = $null
    if (Get-Command "codex" -ErrorAction SilentlyContinue) {
        $codexExe = "codex"
    } elseif (Test-Path "$env:APPDATA\npm\codex.cmd") {
        $codexExe = "$env:APPDATA\npm\codex.cmd"
    } else {
        $vsCodeCodex = Get-ChildItem "$env:USERPROFILE\.vscode\extensions\openai.chatgpt-*\bin\*\codex.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($vsCodeCodex) { $codexExe = $vsCodeCodex.FullName }
    }

    if (-not $codexExe) {
        throw "Codex CLI non trovato sul PC. Esegui 'npm install -g @openai/codex' in PowerShell."
    }

    Set-Location -Path $repoPath

    # Esecuzione a catena: 1) Sagre -> 2) Concerti -> 3) Sport
    $esitiIncompleti = @(
        Esegui-FlussoCodex -NomeFlusso "Sagre" -FileIstruzioni "instruction-sagre-local.txt" -CodexExe $codexExe
        Esegui-FlussoCodex -NomeFlusso "Concerti" -FileIstruzioni "instruction-concerti-local.txt" -CodexExe $codexExe
        Esegui-FlussoCodex -NomeFlusso "Sport" -FileIstruzioni "instruction-sport-local.txt" -CodexExe $codexExe
    )

    if ($esitiIncompleti.Count -gt 0) { throw ($esitiIncompleti -join ' | ') }
    Write-Output 'Operazione completata'
}
catch {
    [Console]::Error.WriteLine("Operazione incompleta: $($_.Exception.Message -replace '\s+', ' ')")
    exit 1
}
finally {
    if ($DEBUG_MODE) {
        Stop-Transcript
    }
}
