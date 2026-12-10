{
  os =
    { pkgs, ... }:
    {
      programs.steam.extraCompatPackages = [
        pkgs.proton-ge-bin
        pkgs.proton-ge-rtsp-bin
        pkgs.proton-rtsp-bin
      ];
      boot.kernelModules = [ "ntsync" ];
    };

  deps =
    modules: with modules; [
      progs.gaming.steam
      progs.vr.nixpkgs-xr
    ];
}
