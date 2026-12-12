cask "claude-bar-limit" do
  version "1.1.1"
  sha256 "76f323cf367984671a45a9fa451fdc0ea40575d00900d6cf0da90e7d178f6d8a"

  url "https://github.com/tfiechowski/claude-bar-limit/releases/download/v#{version}/ClaudeBarLimit-#{version}-macOS.zip"
  name "ClaudeBarLimit"
  desc "Menu-bar display of Claude Code usage limits (unofficial)"
  homepage "https://github.com/tfiechowski/claude-bar-limit"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :ventura

  app "ClaudeBarLimit.app"

  zap trash: "~/Library/Preferences/dev.tfi.claudebarlimit.plist"

  caveats <<~EOS
    ClaudeBarLimit is not notarized by Apple. On first launch macOS may block it:
    open System Settings > Privacy & Security and choose "Open Anyway".
    It requires Claude Code to be installed and signed in.
  EOS
end
