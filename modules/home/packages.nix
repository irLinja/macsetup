{ pkgs, ... }: {
  home.packages = with pkgs; [
    # -- Development Languages & Runtimes --
    nodejs            # Node.js runtime (required by pnpm)
    pnpm              # Fast Node.js package manager
    bun               # Fast JS runtime + package manager (provides bun & bunx)
    uv                # Fast Python package/project manager

    # -- Language Servers (LSP) --
    typescript-language-server  # LSP for JavaScript/TypeScript (tsserver bundled)

    # -- CLI Utilities --
    bruno-cli         # Bruno API client CLI (bru) -- run collections headless
    jq                # JSON processor
    ripgrep           # Fast regex search (rg)
    zsh-completions   # Additional zsh completion definitions
    # terminal-notifier -> Homebrew (modules/darwin/homebrew.nix): cctools ld
    #   SIGTRAP linking it from source on the current nixpkgs pin

    # -- Cloud & Infrastructure --
    azure-cli         # Azure CLI (az). Not the Homebrew cask: it needs python@3.14 from brew, and
                      #   with the old formula's `az` link still there brew skips linking the
                      #   cask's, then removes the formula -- no `az` on PATH
    tflint            # Terraform linter (in no Homebrew tap any more)

    # -- Version Control --
    gh                # GitHub CLI
    pre-commit        # Git hook framework

    # -- Security --
    osv-scanner       # Google OSV vulnerability scanner for dependencies/lockfiles
    vault-bin         # HashiCorp Vault CLI (official binary; unfree, allowed in modules/darwin/packages.nix)

    # -- Databases --
    postgresql        # PostgreSQL client (psql, pg_dump) + server binaries
    mongosh           # MongoDB shell

    # -- Networking --
    wget              # HTTP/FTP downloader

    # -- Media & Other --
    ffmpeg            # Media processing toolkit
    hugo              # Static site generator
    neovim            # Terminal text editor

    # -- Shelved (uncomment to enable) --
    # tmux              # Terminal multiplexer
    # yj                # YAML/JSON/TOML/HCL converter
    # adr-tools         # Architecture Decision Records tool
    # cookiecutter      # Project template scaffolding
    # cue               # CUE data validation language
    # helm-docs         # Auto-generate markdown docs for helm charts
    # aria2             # Multi-protocol parallel downloader
    # mtr               # Network diagnostic (traceroute + ping)
    # openconnect       # VPN client (Cisco/Juniper/etc.)
  ];
}
