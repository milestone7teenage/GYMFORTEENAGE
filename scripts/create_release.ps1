# Script to create GitHub release with IPA artifact
# Requires: GitHub CLI (gh) or GITHUB_TOKEN environment variable

$ErrorActionPreference = "Stop"

# Configuration
$repo = "milestone7teenage/GYMFORTEENAGE"
$tagName = "v1.0.0"
$runId = 43599658176  # Last successful CI run

# Check GitHub CLI
$ghExists = Get-Command "gh" -ErrorAction SilentlyContinue
if ($ghExists) {
    Write-Host "✅ GitHub CLI found"
    
    # Download artifact using gh
    Write-Host "📥 Downloading artifact from run $runId..."
    gh run download $runId --name "unsigned-ipa-for-esign-validation" --dir "./releases"
    
    $ipaFile = Get-ChildItem "./releases" -Filter "*.ipa" | Select-Object -First 1
    if (-not $ipaFile) {
        Write-Host "❌ IPA file not found"
        exit 1
    }
    
    Write-Host "✅ Downloaded: $($ipaFile.FullName)"
    
    # Create release
    Write-Host "🌟 Creating release $tagName..."
    gh release create $tagName `
        --title "Gym For Teenage v1.0.0 - AI Coach with Task Management" `
        --notes "Release v1.0.0 with AI Coach integration and Task Management system.`n`n**New Features:**`n- AI Coach (OpenRouter + Gemini)`n- Task Management (one-time & recurring)`n- Premium UI updates`n`n**Installation:** Download IPA and use ESign or Cydia Impactor for installation." `
        --draft `
        $ipaFile.FullName
    
    Write-Host "✅ Release created!"
    
    # Cleanup
    Remove-Item -Recurse -Force "./releases" -ErrorAction SilentlyContinue
    
} else {
    Write-Host "❌ GitHub CLI not found"
    Write-Host "Please install from: https://cli.github.com/"
    Write-Host "Or set GITHUB_TOKEN environment variable and run the API script"
}
