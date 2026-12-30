{
  inputs,
  pkgs,
  ...
}: {
  services.ollama = {
    enable = true;
    package = inputs.nixpkgsOllama.legacyPackages.${pkgs.stdenv.hostPlatform.system}.ollama-vulkan;
    loadModels = [
      "huihui_ai/qwen3-abliterated:4b-instruct-2507-q4_K_M"
    ];
    environmentVariables = {
      OLLAMA_CONTEXT_LENGTH = "16384";
      OLLAMA_IGPU_ENABLE = "1";
      OLLAMA_MAX_LOADED_MODELS = "1";
      OLLAMA_NUM_PARALLEL = "1";
    };
  };
}
