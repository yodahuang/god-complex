{
  lib,
  buildGoModule,
  fetchFromGitHub,
}:
buildGoModule {
  pname = "terraform-provider-synology-dsm";
  version = "0.8.1-json-project-id";

  src = fetchFromGitHub {
    owner = "batonogov";
    repo = "terraform-provider-synology-dsm";
    rev = "fe744948fad9c13bd6d41eddb15965f593609dba"; # v0.8.1
    hash = "sha256-u9qOx8EURjkxdj7Xxal5IKhgHL89bybuwlPpmRcOB7k=";
  };
  vendorHash = "sha256-9qUoWQzlJB5HFtpwonKmm1ljfJr00GFDZK8+w3NzeX0=";

  # DSM requires JSON-string IDs. Raw UUID form fields can yield error 2104
  # even when the project exists. Includes the wire-level regression test.
  patches = [./json-project-id.patch];
  subPackages = ["."];
  doCheck = true;
  ldflags = ["-s" "-w" "-X main.version=0.8.1-json-project-id"];

  meta = {
    description = "Synology DSM provider with JSON-encoded Project IDs";
    license = lib.licenses.mpl20;
    mainProgram = "terraform-provider-synology-dsm";
  };
}
