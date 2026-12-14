{pkgs}:
pkgs.rustPlatform.buildRustPackage rec {
  pname = "matrix-commander-rs";
  version = "0.14.0";
  src = pkgs.fetchFromGitHub {
    owner = "8go";
    repo = "matrix-commander-rs";
    rev = "v${version}";
    hash = "sha256-hxEI/fQMuqLf5vnUxicah0opqsUo/a7zFKlEu1mbRLM=";
  };
  cargoHash = "sha256-1yreeG1KxQFvjDNCD32KnvA8f3zsGdoK3FtZtweu7qQ=";
  nativeBuildInputs = [pkgs.pkg-config pkgs.perl pkgs.cmake];
  buildInputs = [pkgs.openssl pkgs.sqlite];
  env.OPENSSL_NO_VENDOR = "1";
  preBuild = "unset AWS_LC_SYS_USE_SYSTEM";
  doCheck = false;
  meta.mainProgram = "matrix-commander-rs";
}
