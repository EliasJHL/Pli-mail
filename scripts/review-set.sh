#!/bin/zsh
# Captures the full review set into Review/ and runs the behaviour checks. Each scene is prepared
# in the background and brought forward only for its capture.
cd "$(dirname "$0")/.."
scenes=(
  "inbox light 1-inbox-light" "inbox dark 2-inbox-dark" "narrow light 1b-narrow"
  "inbox light 1c-compact -list.density compact" "code light 3-code" "summary light 4-summary"
  "palette dark 5-palette-dark" "commands dark 5b-commands-dark" "palette light 5c-palette-light"
  "composer light 6-composer" "writingTools light 6b-writing-tools" "proposalApplied light 6c-proposal-applied"
  "writingTools dark 6d-writing-tools-dark"
  "intelligence light 7-intelligence" "intelligence dark 7b-intelligence-dark"
  "intelligenceUnavailable light 7c-intelligence-unavailable"
  "notch dark 8-notch" "notchCompact dark 8b-notch-compact" "notchCopied dark 8c-notch-copied"
  "notchQueue dark 8d-notch-queue" "notchNoNotch dark 8e-notch-no-notch -PliForceNoNotch YES"
  "notchFullscreen dark 8f-notch-fullscreen" "notchHover dark 8g-notch-hover"
  "notchReducedMotion dark 8h-notch-reduced-motion" "notchAutoDismiss dark none" "notchFocus dark none"
  "newsletterEnd dark 9-html-end-dark" "newsletterEnd light 9b-html-end-light" "translate light 10-translate"
  "gallery light 11-gallery" "about light 12-about" "menubar light 13-menubar" "menubarCopied dark 13b-menubar-copied"
  "palette dark 14-reduce-transparency -PliReduceTransparency YES" "palette light 14b-increase-contrast -PliIncreaseContrast YES"
  "welcome light 15-welcome" "welcome dark 15b-welcome-dark" "setup light 16-setup" "setupForm dark 16b-setup-form"
  "library light 17-library" "library dark 17b-library-dark" "librarySyncing light 17c-syncing"
  "libraryOffline dark 17d-offline" "librarySignIn light 17e-sign-in-failed" "libraryRetry dark 17f-retry"
)
for scene in $scenes; do
  print -- "== $scene"
  scripts/capture.sh ${=scene} 2>&1 | grep -vE "^Captured"
done
