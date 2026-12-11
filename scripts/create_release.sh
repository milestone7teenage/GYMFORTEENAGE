#!/bin/bash
# Script to create GitHub release with IPA artifact
# Usage: ./create_release.sh "Release Version" "Release Name" "Release Notes"

set -euo pipefail

# Check if GitHub CLI is installed
if ! command -v gh &> /dev/null; then
    echo "❌ GitHub CLI (gh) is not installed."
    echo "Install from: https://cli.github.com/"
    exit 1
fi

# Check if logged in
if ! gh auth status &> /dev/null; then
    echo "❌ Not logged in to GitHub."
    echo "Run: gh auth login"
    exit 1
fi

VERSION="${1:-v1.0.0}"
NAME="${2:-Release $VERSION}"
NOTES="${3:-See CHANGELOG.md for details.}"

REPO="milestone7teenage/GYMFORTEENAGE"
WORKFLOW="ios.yml"
ARTIFACT_NAME="unsigned-ipa-for-esign-validation"

echo "🔍 Finding latest successful workflow run..."

# Get latest successful workflow run
RUN_ID=$(gh api repos/$REPO/actions/workflows/$WORKFLOW/runs \
    --jq '.workflow_runs[] | select(.conclusion=="success") | .id' \
    --paginate 2>/dev/null | head -1)

if [ -z "$RUN_ID" ]; then
    echo "❌ No successful workflow run found."
    exit 1
fi

echo "📋 Workflow run: $RUN_ID"

# Download artifact
echo "📥 Downloading artifact..."
gh run download "$RUN_ID" \
    --name "$ARTIFACT_NAME" \
    --dir "./releases"

IPA_FILE=$(ls "./releases/$ARTIFACT_NAME-"*.ipa 2>/dev/null | head -1)

if [ -z "$IPA_FILE" ]; then
    echo "❌ IPA file not found in artifacts."
    exit 1
fi

echo "✅ Downloaded: $IPA_FILE"

# Create release
echo "🌟 Creating release: $VERSION"
gh release create "$VERSION" \
    --title "$NAME" \
    --notes "$NOTES" \
    --draft \
    "$IPA_FILE"

echo "✅ Release created: https://github.com/$REPO/releases/tag/$VERSION"
echo "📌 Marked as draft. Review and publish when ready."

# Cleanup
rm -rf "./releases"
