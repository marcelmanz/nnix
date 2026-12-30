{
  config,
  _lib,
  services,
  ...
}: {
  services.paperless = {
    enable = true;
    port = services.paperless.port;
    address = "127.0.0.1";

    passwordFile = config.sops.secrets.paperless_admin_password.path;

    settings = {
      PAPERLESS_URL = "https://paperless.marcel.cool";
      PAPERLESS_ALLOWED_HOSTS = "paperless.marcel.cool,127.0.0.1,localhost";
      PAPERLESS_DBHOST = "/run/postgresql";
      PAPERLESS_DBNAME = "paperless";
      PAPERLESS_DBUSER = "paperless";
      # Setting PAPERLESS_OCR_LANGUAGE (e.g. "eng+spa") makes paperless build locally instead of coming from the cache.
      PAPERLESS_TIME_ZONE = config.time.timeZone;
    };
  };

  sops.secrets."paperless_api" = {};
  sops.secrets."paperless_admin_password" = {
    owner = "paperless";
  };
}
