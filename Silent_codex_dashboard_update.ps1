$DEBUG_MODE = $false

$repoPath = "C:\Vincenzo\Others Workspace\git-dashboard"
$logFile = "$PSScriptRoot\dashboard_codex_log.txt"
$script:haErrori = $false

if ($DEBUG_MODE) {
    Start-Transcript -Path $logFile -Append
}

function Esegui-FlussoCodex {
    param (
        [string]$NomeFlusso,
        [string]$FileIstruzioni,
        [string]$CodexExe
    )

    Write-Host "`n==========================================" -ForegroundColor Cyan
    Write-Host "AVVIO FLUSSO: $NomeFlusso ($FileIstruzioni)" -ForegroundColor Cyan
    Write-Host "==========================================" -ForegroundColor Cyan

    if (-not (Test-Path $FileIstruzioni)) {
        throw "File istruzioni non trovato nella cartella del repository: $FileIstruzioni"
    }

    # 1. Allinea il repository locale prima del singolo flusso
    git fetch origin main
    if ($LASTEXITCODE -ne 0) { throw "Errore durante git fetch origin main ($NomeFlusso)" }
    git reset --hard origin/main
    if ($LASTEXITCODE -ne 0) { throw "Errore durante git reset --hard ($NomeFlusso)" }

    # 2. Lancia Codex CLI ignorando brain/contesti esterni ed eseguendo solo il file di istruzioni
    $prompt = @"
IGNORA COMPLETAMENTE qualsiasi brain, memoria persistente, file AGENTS.md, istruzioni globali o regole esterne presenti nel workspace o nelle sottocartelle.
Leggi integralmente ed esegui UNICAMENTE e DIRETTAMENTE le istruzioni contenute nel file '$FileIstruzioni' nella cartella corrente per aggiornare 'dashboard.json' in locale.
"@

    & $CodexExe exec `
      -c 'approval_policy="never"' `
      -c 'sandbox_mode="workspace-write"' `
      -c 'model_reasoning_effort="medium"' `
      -c 'web_search="live"' `
      $prompt

    if ($LASTEXITCODE -ne 0) {
        throw "Codex CLI ha restituito un codice di uscita anomalo ($LASTEXITCODE) durante il flusso $NomeFlusso."
    }

    # 3. Se dashboard.json è stato modificato, esegue commit e push con retry
    $modifiche = git status --porcelain dashboard.json
    if ($modifiche) {
        $maxTentativi = 3
        $pubblicato = $false

        for ($i = 1; $i -le $maxTentativi; $i++) {
            $romeTz = [System.TimeZoneInfo]::FindSystemTimeZoneById("W. Europe Standard Time")
            $romeTime = [System.TimeZoneInfo]::ConvertTimeFromUtc((Get-Date).ToUniversalTime(), $romeTz)
            $commitMsg = "Aggiornamento Schedulato $NomeFlusso - " + $romeTime.ToString("dd/MM/yyyy - HH:mm") + " (Europe/Rome)"

            git add dashboard.json
            git commit -m "$commitMsg"

            git push origin main
            if ($LASTEXITCODE -eq 0) {
                $pubblicato = $true
                Write-Output "[$NomeFlusso] PUBBLICATO con successo: $commitMsg"
                break
            } else {
                Write-Warning "[$NomeFlusso] Conflitto Git al tentativo $i. Riprovo sincronizzazione..."
                git reset --soft HEAD~1
                git stash push -m "temp_$NomeFlusso" dashboard.json
                git pull --rebase origin main
                git stash pop
            }
        }

        if (-not $pubblicato) {
            throw "[$NomeFlusso] NON PUBBLICATO dopo $maxTentativi tentativi di push."
        }
    } else {
        Write-Output "[$NomeFlusso] Nessuna modifica su dashboard.json da pubblicare."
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
    Esegui-FlussoCodex -NomeFlusso "Sagre" -FileIstruzioni "instruction-sagre-local.txt" -CodexExe $codexExe
    Esegui-FlussoCodex -NomeFlusso "Concerti" -FileIstruzioni "instruction-concerti-local.txt" -CodexExe $codexExe
    Esegui-FlussoCodex -NomeFlusso "Sport" -FileIstruzioni "instruction-sport-local.txt" -CodexExe $codexExe

    Write-Host "`nTutti i flussi completati correttamente." -ForegroundColor Green
}
catch {
    $script:haErrori = $true
    Write-Error "ERRORE CRITICO NELLO SCRIPT: $_"
}
finally {
    if ($DEBUG_MODE) {
        Stop-Transcript
    }
    if ($script:haErrori) {
        Write-Host "`n--- ATTENZIONE: SI E' VERIFICATO UN ERRORE ---" -ForegroundColor Red
        Read-Host "Premi INVIO per chiudere"
    }
}
