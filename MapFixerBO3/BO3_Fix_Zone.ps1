<#
 BO3 Custom Zombies - Correcteur "ERROR: Could not find zone 'xx_zm_nomdelamap'"

 CAUSE : le jeu charge la zone LOCALISEE correspondant a la langue du jeu
 (fr_ pour francais, de/ge_ pour allemand...). La plupart des maps custom
 (Workshop ou usermaps) ne contiennent que la zone anglaise (en_zm_xxx.ff).
 => erreur fatale au lancement.

 SOLUTION : copier en_<zone>.* vers <langue>_<zone>.* pour toutes les maps.

 Utilisation :
   - Double-clic sur BO3_Fix_Zone.bat (mode interactif), ou
   - .\BO3_Fix_Zone.ps1                               (repare toutes les maps pour la langue du jeu)
   - .\BO3_Fix_Zone.ps1 -Zone fr_zm_radiatorsprings   (repare uniquement cette map)
   - .\BO3_Fix_Zone.ps1 -AllLanguages                 (cree toutes les langues pour toutes les maps)
   - .\BO3_Fix_Zone.ps1 -DryRun                       (simulation, ne modifie rien)
   - .\BO3_Fix_Zone.ps1 -Undo                         (supprime les fichiers crees par ce script)
#>
[CmdletBinding()]
param(
    [string]$Zone,
    [switch]$AllLanguages,
    [switch]$DryRun,
    [switch]$Undo
)

$ErrorActionPreference = 'Continue'
$AppId   = '311210'   # Call of Duty: Black Ops III
$here    = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$logFile = Join-Path $here 'bo3_zone_fix_created.txt'

# Prefixes de langue possibles (les prefixes exacts varient selon les versions, on les couvre tous)
$AllLangPrefixes = 'en','fr','ge','de','sp','es','it','jp','ru','po','br','ko','cn'
$LangMap = @{
    english='en'; french='fr'; german='ge'; spanish='sp'; italian='it'; japanese='jp'
    russian='ru'; polish='po'; brazilian='br'; portuguese='br'; koreana='ko'; schinese='cn'; tchinese='cn'
}

function Write-Info($m) { Write-Host $m -ForegroundColor Cyan }
function Write-Ok($m)   { Write-Host $m -ForegroundColor Green }
function Write-Warn($m) { Write-Host $m -ForegroundColor Yellow }
function Write-Err($m)  { Write-Host $m -ForegroundColor Red }

# ---------- UNDO ----------
if ($Undo) {
    if (-not (Test-Path $logFile)) { Write-Warn "Aucun journal trouve ($logFile). Rien a annuler."; return }
    $n = 0
    foreach ($p in (Get-Content $logFile)) {
        if ($p -and (Test-Path -LiteralPath $p)) { Remove-Item -LiteralPath $p -Force; $n++; Write-Host "Supprime : $p" }
    }
    Remove-Item $logFile -Force
    Write-Ok "$n fichier(s) supprime(s)."
    return
}

# ---------- Localisation de Steam ----------
function Get-SteamLibraries {
    $paths = New-Object System.Collections.Generic.List[string]
    $steam = $null
    foreach ($k in 'HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam') {
        try {
            $v = Get-ItemProperty $k -ErrorAction Stop
            $c = if ($v.SteamPath) { $v.SteamPath } else { $v.InstallPath }
            if ($c) { $steam = ($c -replace '/','\'); break }
        } catch {}
    }
    if ($steam) {
        $paths.Add($steam)
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($line in (Get-Content $vdf)) {
                if ($line -match '"path"\s+"([^"]+)"') { $paths.Add(($Matches[1] -replace '\\\\','\')) }
            }
        }
    }
    # Plan B : emplacements usuels sur tous les disques
    foreach ($d in (Get-PSDrive -PSProvider FileSystem)) {
        foreach ($s in 'SteamLibrary','Steam','Program Files (x86)\Steam','Program Files\Steam','Games\Steam','Games\SteamLibrary') {
            $c = Join-Path $d.Root $s
            if (Test-Path (Join-Path $c 'steamapps')) { $paths.Add($c) }
        }
    }
    $paths | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique
}

Write-Info "=== BO3 Zone Fixer ==="
$libs = @(Get-SteamLibraries)
if ($libs.Count -eq 0) { Write-Err "Steam introuvable. Installez/lancez Steam ou verifiez l'installation."; return }

$gameDir = $null; $gameLang = $null; $roots = @()
foreach ($lib in $libs) {
    $manifest = Join-Path $lib "steamapps\appmanifest_$AppId.acf"
    $cand     = Join-Path $lib 'steamapps\common\Call of Duty Black Ops III'
    if (Test-Path $cand) {
        if (-not $gameDir) { $gameDir = $cand }
        foreach ($sub in 'usermaps','mods') {
            $p = Join-Path $cand $sub
            if (Test-Path $p) { $roots += $p }
        }
    }
    if ((Test-Path $manifest) -and -not $gameLang) {
        $txt = Get-Content $manifest -Raw
        if ($txt -match '"language"\s+"([^"]+)"') { $gameLang = $Matches[1] }
    }
    $ws = Join-Path $lib "steamapps\workshop\content\$AppId"
    if (Test-Path $ws) { $roots += $ws }
}
$roots = $roots | Select-Object -Unique

if (-not $gameDir) { Write-Warn "Dossier du jeu BO3 non trouve (les maps Workshop seront quand meme analysees)." }
else { Write-Host "Jeu BO3          : $gameDir" }
if ($gameLang) { Write-Host "Langue du jeu    : $gameLang" } else { Write-Warn "Langue du jeu non detectee dans Steam." }
Write-Host "Dossiers analyses :"; $roots | ForEach-Object { Write-Host "  - $_" }
if ($roots.Count -eq 0) { Write-Err "Aucun dossier de maps (usermaps / workshop) trouve."; return }

# ---------- Zone cible (collee depuis l'erreur ou tapee) ----------
if (-not $Zone -and -not $AllLanguages -and [Environment]::UserInteractive) {
    Write-Host ""
    $Zone = Read-Host "Collez l'erreur ou le nom de zone (ex: fr_zm_radiatorsprings) - ENTREE = reparer TOUTES les maps"
}

$zonePrefix = $null; $zoneRest = $null
if ($Zone) {
    $z = $Zone.Trim()
    if ($z -match "'([a-z]{2}_[^']+)'") { $z = $Matches[1] }          # extrait depuis le message d'erreur complet
    $z = $z -replace '\.(ff|pak)$',''
    if ($z -match '^(?<p>[a-z]{2})_(?<r>(?:zm|mp|cp)_.+)$') {
        $zonePrefix = $Matches.p; $zoneRest = $Matches.r
    } else {
        Write-Err "Nom de zone non reconnu : '$Zone' (attendu : fr_zm_nomdelamap)"; return
    }
    Write-Host "Zone ciblee      : ${zonePrefix}_$zoneRest"
}

# ---------- Prefixes a creer ----------
if ($zonePrefix)         { $targets = @($zonePrefix) }
elseif ($AllLanguages)   { $targets = $AllLangPrefixes | Where-Object { $_ -ne 'en' } }
else {
    $p = if ($gameLang -and $LangMap.ContainsKey($gameLang.ToLower())) { $LangMap[$gameLang.ToLower()] } else { 'fr' }
    if ($p -eq 'en') {
        Write-Warn "Le jeu est en anglais : la zone en_ existe deja normalement. Utilisez -Zone ou -AllLanguages si erreur."
        $targets = @('fr')
    } else { $targets = @($p) }
}
Write-Host "Langues a creer  : $($targets -join ', ')"
Write-Host ""

# ---------- Analyse des fichiers de zone ----------
$rx = '^(?<lang>' + ($AllLangPrefixes -join '|') + ')_(?<rest>(?:zm|mp|cp)_.+)$'
$groups = @{}
foreach ($f in (Get-ChildItem -LiteralPath $roots -Recurse -File -ErrorAction SilentlyContinue)) {
    if ($f.Name -match $rx) {
        $lang = $Matches.lang; $rest = $Matches.rest
        $key = $f.DirectoryName + '|' + $rest
        if (-not $groups.ContainsKey($key)) { $groups[$key] = @{ Dir = $f.DirectoryName; Rest = $rest; Files = @{} } }
        $groups[$key].Files[$lang] = $f
    }
}

$created = 0; $already = 0; $matched = 0; $failed = 0
foreach ($g in $groups.Values) {
    if ($zoneRest -and -not ($g.Rest -like "$zoneRest.*")) { continue }
    $matched++
    foreach ($t in $targets) {
        if ($g.Files.ContainsKey($t)) { $already++; continue }
        $src = if ($g.Files.ContainsKey('en')) { $g.Files['en'] } else { ($g.Files.Values | Select-Object -First 1) }
        if (-not $src -or $src.Length -eq 0) { Write-Err "Source vide/corrompue : $($g.Dir)\$($g.Rest)"; $failed++; continue }
        $dst = Join-Path $g.Dir ("{0}_{1}" -f $t, $g.Rest)
        if ($DryRun) { Write-Warn "[SIMULATION] $($src.Name) -> $(Split-Path $dst -Leaf)  ($($g.Dir))"; $created++; continue }
        try {
            Copy-Item -LiteralPath $src.FullName -Destination $dst -ErrorAction Stop
            Add-Content -Path $logFile -Value $dst
            Write-Ok "Cree : $dst"
            $created++
        } catch { Write-Err "Echec : $dst ($($_.Exception.Message))"; $failed++ }
    }
}

# ---------- Diagnostic ----------
Write-Host ""
Write-Info "=== Resultat ==="
Write-Host "Zones trouvees : $matched | Fichiers crees : $created | Deja presents : $already | Echecs : $failed"

if ($matched -eq 0) {
    Write-Err "Aucun fichier de zone correspondant n'a ete trouve."
    if ($zoneRest) {
        $base = $zoneRest -replace '^(zm|mp|cp)_',''
        Write-Host "Recherche de fichiers ressemblant a '$base' :"
        $hits = Get-ChildItem -LiteralPath $roots -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "*$base*" }
        if ($hits) { $hits | ForEach-Object { Write-Host "  - $($_.FullName)" } } else { Write-Host "  (aucun)" }
    }
    Write-Warn @"
Causes probables :
  1) La map n'est pas (completement) telechargee : desabonnez-vous puis reabonnez-vous sur le Workshop,
     ou fermez Steam et relancez-le pour finir le telechargement.
  2) La map n'est pas installee dans usermaps\ ou dans le dossier Workshop 311210.
  3) Fichiers de la map corrompus/incomplets : reinstallez-la depuis sa source.
"@
}
elseif ($created -gt 0 -and -not $DryRun) {
    Write-Ok "Corrige. Relancez Black Ops III et la map."
}
elseif ($created -eq 0 -and $already -gt 0) {
    Write-Warn "Les zones localisees existent deja. Si l'erreur persiste, verifiez l'integrite des fichiers du jeu (Steam > BO3 > Proprietes > Fichiers installes) ou passez le jeu en anglais."
}

Write-Host ""
Write-Host "Astuce : les erreurs 'Could not find material' au-dessus de l'erreur fatale sont des consequences de la zone manquante." -ForegroundColor DarkGray
Write-Host "Alternative sans script : Steam > BO3 > Proprietes > Langue > English." -ForegroundColor DarkGray
Write-Host "Pour annuler : .\BO3_Fix_Zone.ps1 -Undo" -ForegroundColor DarkGray
