$ErrorActionPreference = 'Stop'

if ($args[0] -ceq '--biometa-cmd') {
    $args = @($args | Select-Object -Skip 1)
    $paramsIndex = [Array]::IndexOf($args, '--params') + 1
    if ($paramsIndex -gt 0 -and $paramsIndex -lt $args.Count -and
        $args[$paramsIndex] -match '^\s*\{\s*[^"}\s]') {
        # -File has already interpreted the embedded quotes. Recover the JSON object
        # from the raw command line, then use the decoded argv for all other options.
        $marker = '" --biometa-cmd '
        $raw = [Environment]::CommandLine
        $offset = $raw.IndexOf($marker, [StringComparison]::Ordinal)
        if ($offset -ge 0) {
            $raw = $raw.Substring($offset + $marker.Length)
            $unquoted = '[^\s"\\]+|\\+(?![\\"])|(?:\\\\)*\\"'
            $quoted = '(?:\\\\)*"(?:[^"\\]+|\\+(?![\\"])|(?:\\\\)*\\")*(?:\\\\)*"'
            $token = "(?>(?:$unquoted|$quoted)+)(?=\s|$)"
            $pattern = '\A(?:\s*' + $token + ')*?\s+--params\s+' +
                '(?<wrapper>")?\s*(?<json>\{\s*(?=["}])' +
                '(?>[^{}"]+|"(?:\\.|[^"\\])*"|(?<nested>\{)|(?<-nested>\}))*' +
                '(?(nested)(?!))\})(?(wrapper)")(?=\s|$)'
            $match = [regex]::Match($raw, $pattern)
            if ($match.Success) {
                $tail = $raw.Substring($match.Length)
                $tailCount = [regex]::Matches($tail, $token).Count
                $suffixStart = $args.Count - $tailCount
                if ($suffixStart -gt $paramsIndex) {
                    $args = @($args | Select-Object -First $paramsIndex) +
                        @($match.Groups['json'].Value) + @($args | Select-Object -Skip $suffixStart)
                }
            }
        }
    }
}

$command = $args[0]
$nativeCommands = @('qc-matrix', 'map-genes', 'matrix-algo', 'ppi-filter', 'gmt-filter')
$rCommands = @('list', 'schema', 'run', 'workflow', 'redraw', 'export', 'db-status', 'db-sync')

if (!$command -or $command -cin @('--help', '-h', 'help')) {
    @'
Usage: biometa <command> [options]

  list
  db-status
  db-sync [--sources go,kegg,reactome,kegg_compound] [--species human,mouse] [--pathways map00010,map00020] [--force]
  schema <tool_id>
  run <tool_id> --input <file> [--params <JSON-or-file>] --out <job_dir>
  workflow <bulk|sc_workflow|metabolomics|preset.json> --input <file> [--params <JSON-or-file>] --out <workflow_dir>
           [--steps <tool1,tool2,...>] [--resume]
  redraw --job <job_dir> --out <out_dir> [--palette <name>] [--dpi <N>] [--width <in>] [--height <in>]
  export --job <job_dir> --out <out_dir>

Native commands: qc-matrix, map-genes, matrix-algo, ppi-filter, gmt-filter
Use biometa <native-command> --help for its options.
R commands write one UTF-8 JSON line. See app/docs/biometa-skill.md.
'@
    exit 0
}

# Windows PowerShell's native invocation can drop embedded double quotes.
# Quote argv for the Windows C runtime, including backslashes before quotes.
function Quote-BiometaArgument([string]$Value) {
    '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

$start = New-Object Diagnostics.ProcessStartInfo
$start.UseShellExecute = $false
$start.WorkingDirectory = (Get-Location).ProviderPath
$forward = $args
$errorCode = 'BW-S01'
try {
    if ($command -cin $nativeCommands) {
        $start.FileName = Join-Path $PSScriptRoot 'app/bin/biometa-core.exe'
        if (!(Test-Path -LiteralPath $start.FileName -PathType Leaf)) {
            throw 'app/bin/biometa-core.exe was not found.'
        }
    } elseif ($command -cin $rCommands) {
        $errorCode = 'BW-R03'
        $settingsPath = Join-Path $PSScriptRoot 'app/results/toolbox/settings.json'
        $settings = $null
        if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
            try { $settings = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json }
            catch { [Console]::Error.WriteLine('Could not read the saved biometa runtime settings.') }
        }
        . (Join-Path $PSScriptRoot 'launcher/environment.ps1')
        $rscript = [string]$settings.rscript
        $probe = $null
        if ($rscript -and (Split-Path -Leaf $rscript) -ieq 'Rscript.exe' -and
            (Test-Path -LiteralPath $rscript -PathType Leaf)) {
            $rscript = (Resolve-Path -LiteralPath $rscript).ProviderPath
            try { $probe = Invoke-BiometaR $rscript '--vanilla -e "cat(as.character(getRversion()))"' }
            catch { [Console]::Error.WriteLine($_.Exception.Message) }
        }
        if (!$probe -or $probe.code -ne 0) {
            $runtime = Find-BiometaR $PSScriptRoot | Select-Object -First 1
            if (!$runtime) { throw 'Rscript.exe was not found. Configure R with Setup.cmd.' }
            $rscript = $runtime.path
            $version = $runtime.version
        } else { $version = $probe.stdout.Trim() }
        $start.FileName = $rscript
        $start.EnvironmentVariables.Remove('R_HOME')
        $start.EnvironmentVariables['LC_ALL'] = 'English_United States.utf8'
        if ($settings.library_r -eq $version -and $settings.package_library -and
            (Test-Path -LiteralPath $settings.package_library -PathType Container)) {
            $start.EnvironmentVariables['R_LIBS_USER'] = $settings.package_library
        }
        $forward = @('--vanilla', (Join-Path $PSScriptRoot 'app/cli_runner.R')) + $args
    } else {
        throw "Unknown command: $command. Use biometa --help."
    }

    $start.Arguments = ($forward | ForEach-Object { Quote-BiometaArgument $_ }) -join ' '
    $process = [Diagnostics.Process]::Start($start)
    try {
        $process.WaitForExit()
        exit $process.ExitCode
    } finally { $process.Dispose() }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    if ($command -cin $rCommands) {
        $tool = if ($command -cin @('schema', 'run')) { $args[1] } else { $null }
        $response = @{status = 'error'; tool = $tool; job_id = $null; outputs = @{};
            metrics = @{}; error_code = $errorCode; error = 'Could not start the R runner.'}
        if ($command -ceq 'workflow') {
            $response.Remove('tool')
            $response.Remove('job_id')
            $response.workflow = $args[1]
            $response.steps_completed = @()
            $response.steps_skipped = @()
        }
        [Console]::WriteLine(($response | ConvertTo-Json -Compress))
    }
    exit 1
}
