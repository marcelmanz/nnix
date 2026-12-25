{
  pkgs,
  crane,
  inputs,
}: let
  craneLib = crane.mkLib pkgs;
  call = name: import ../packages/${name}/package.nix {inherit craneLib pkgs;};
in
  final: prev: {
    lsv = call "lsv";
    ink-md = call "ink-md";
    merman-cli = call "merman-cli";
    audio-select = call "audio-select";
    rff = call "rff";
    pulseaudio-next-output = call "pulseaudio-next-output";
    git-commit-search = call "git-commit-search";
    ferrosonic = call "ferrosonic";
    ratspace = import ../packages/ratspace/package.nix {inherit craneLib pkgs inputs;};
    reedline-bash = import ../packages/reedline-bash/package.nix {inherit craneLib pkgs inputs;};
  }
