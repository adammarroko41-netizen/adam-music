# Pushes the current branch, runs the CI workflow on it and waits; exits 1 if CI fails.
# Usage: powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 [-Only AdamMusicTests/PlaybackQueueTests] [-Iterations 1]
param([string]$Only = "AdamMusicTests", [int]$Iterations = 1)
$branch = git rev-parse --abbrev-ref HEAD
git push -q -u origin $branch
if ($LASTEXITCODE -ne 0) { exit 1 }
$before = gh run list --workflow ci.yml --branch $branch --event workflow_dispatch --limit 1 --json databaseId --jq ".[0].databaseId"
gh workflow run ci.yml --ref $branch -f only=$Only -f iterations=$Iterations
if ($LASTEXITCODE -ne 0) { exit 1 }
do {
    Start-Sleep -Seconds 5
    $id = gh run list --workflow ci.yml --branch $branch --event workflow_dispatch --limit 1 --json databaseId --jq ".[0].databaseId"
} while (-not $id -or $id -eq $before)
gh run watch $id --exit-status --interval 20 | Select-Object -Last 15
if ($LASTEXITCODE -ne 0) {
    gh run view $id --log-failed | Select-Object -Last 150
    exit 1
}
Write-Output "CI OK: https://github.com/$(gh repo view --json nameWithOwner --jq .nameWithOwner)/actions/runs/$id"
