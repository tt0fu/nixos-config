{
  inputs = {
    rbxport = {
      url = "github:chrisle/rbxport";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  home =
    {
      inputs,
      pkgs,
      ...
    }:
    {
      home.packages = [
        (inputs.rbxport.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
          appimage = pkgs.fetchurl {
            url = "https://download.rbxport.com/rbxport-1.11.0-linux-x86_64.AppImage";
            hash = "sha256-OlbUHQThnD6DwWFyCqAImtd0tahVNBQe5z5JavDJRJ4=";
          };
        })
      ];
    };
}
