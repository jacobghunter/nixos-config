_:

{
  # For Claude Code's PR workflow (see CLAUDE.md). `gh auth login` once; the
  # credential helper then lets plain `git push` over HTTPS use that login,
  # so the server needs no GitHub SSH key.
  programs.gh = {
    enable = true;
    gitCredentialHelper.enable = true;
    settings.git_protocol = "https";
  };
}
