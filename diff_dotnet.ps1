param(
    [Parameter(Mandatory = $true)][string] $Left,
    [Parameter(Mandatory = $true)][string] $Right
)

# Path to your dnSpy.Console.exe
$dnspyLocal = Join-Path $PSScriptRoot "dnSpy.Console.exe"

if (Test-Path $dnspyLocal) {
    $dnspy = $dnspyLocal
}
else {
    # Try PATH
    $dnspyPath = Get-Command "dnSpy.Console.exe" -ErrorAction SilentlyContinue
    if ($dnspyPath) {
        $dnspy = $dnspyPath.Source
    }
    else {
        Write-Error "dnSpy.Console.exe not found in local folder or PATH. Please install or copy it here."
        exit 1
    }
}
# Output folders
$baseOut = Join-Path $PSScriptRoot "_decompiled"
$leftOut  = Join-Path $baseOut "Left"
$rightOut = Join-Path $baseOut "Right"

# Ensure output dirs are clean
if (Test-Path $baseOut) { Remove-Item $baseOut -Recurse -Force }
New-Item -ItemType Directory -Force -Path $leftOut, $rightOut | Out-Null

Write-Host "Decompiling $Left..."
& $dnspy `
  -l C# -o $leftOut $Left `
  --no-sln --no-resources --no-resx --no-baml --no-color --spaces 4 `
  --no-xml-doc --no-tokens `
  --sort-members --sort-custom-attrs --system-first --full-names --no-src-order

Write-Host "Decompiling $Right..."
& $dnspy `
  -l C# -o $rightOut $Right `
  --no-sln --no-resources --no-resx --no-baml --no-color --spaces 4 `
  --no-xml-doc --no-tokens `
  --sort-members --sort-custom-attrs --system-first --full-names --no-src-order

Write-Host "Running diff..."

$diffFile = Join-Path $baseOut "dll_diff.txt"

if (Get-Command git -ErrorAction SilentlyContinue) {
    # Git will show new/deleted files if run on folders directly
    git diff --no-index --no-prefix --ignore-cr-at-eol $leftOut $rightOut `
        | Out-File -FilePath $diffFile -Encoding UTF8
    Write-Host "Diff written to $diffFile"
}
else {
    Write-Host "Git not found, using robocopy + fc fallback..."

    # Step 1: find files only in Left or Right
    $onlyLeft  = Join-Path $baseOut "only_in_left.txt"
    $onlyRight = Join-Path $baseOut "only_in_right.txt"

    robocopy $leftOut  $rightOut /L /NJH /NJS /NS /NC /NFL /NDL /NP /NJH /MIR /XX | `
        Select-String "EXTRA File" | Out-File $onlyLeft
    robocopy $rightOut $leftOut  /L /NJH /NJS /NS /NC /NFL /NDL /NP /NJH /MIR /XX | `
        Select-String "EXTRA File" | Out-File $onlyRight

    # Step 2: compare matching files with fc
    $filesLeft = Get-ChildItem -Recurse $leftOut
    $filesRight = Get-ChildItem -Recurse $rightOut

    $fcOut = New-Object System.Collections.Generic.List[string]
    foreach ($f in $filesLeft) {
        $rel = $f.FullName.Substring($leftOut.Length).TrimStart('\')
        $other = Join-Path $rightOut $rel
        if (Test-Path $other) {
            $result = & fc /N /U /W $f.FullName $other
            if ($LASTEXITCODE -ne 0) {
                $fcOut.Add("==== DIFF in $rel ====")
                $fcOut.AddRange($result)
                $fcOut.Add("")
            }
        }
    }

    # Write everything into one diff file
    "=== Files only in Left ===" | Out-File $diffFile -Encoding UTF8
    Get-Content $onlyLeft | Out-File $diffFile -Append
    "=== Files only in Right ===" | Out-File $diffFile -Append
    Get-Content $onlyRight | Out-File $diffFile -Append
    "=== Content differences ===" | Out-File $diffFile -Append
    $fcOut | Out-File $diffFile -Append

    Write-Host "Diff written to $diffFile"
}
