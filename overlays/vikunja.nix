{inputs}: final: prev: let
  src = inputs.vikunja;
  version = "2.8.0-unstable-${builtins.substring 0 8 src.lastModifiedDate}";
  # All hashes go stale on every `nix flake update vikunja`.
  frontend = prev.vikunja.frontend.overrideAttrs (old: rec {
    inherit src version;
    sourceRoot = "source/frontend";
    pnpmDeps = final.fetchPnpmDeps {
      inherit (old) pname;
      inherit src version sourceRoot;
      pnpm = final.pnpm_12;
      fetcherVersion = 5;
      hash = "sha256-6R88EwrN35KVNK4ln58bp+XTUNfaPxMeCqZutbPJYe4=";
    };
  });
  veans = prev.vikunja.veans.overrideAttrs {
    inherit src version;
    vendorHash = "sha256-cCRPfJDZXIlufMg3SkqtI7Hb5Dphu2Eofxuls3eSS+Q=";
  };
in {
  vikunja-git = prev.vikunja.overrideAttrs {
    inherit src version frontend veans;
    vendorHash = "sha256-IWowYwcpP9AOPf+n5a5LD6f7hbPxyDBA6FB9X1IsbrE=";
  };

  vikunja-nightly =
    prev.runCommand "vikunja-nightly" {
      meta.mainProgram = "vikunja";
      nativeBuildInputs = [final.unzip];
    } ''
      unzip -p ${inputs.vikunja-nightly} vikunja-unstable-linux-amd64 > vikunja
      install -Dm755 vikunja $out/bin/vikunja
    '';
}
