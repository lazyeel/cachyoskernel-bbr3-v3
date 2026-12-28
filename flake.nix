{
  description = "Automated CachyOS Server Kernel with native BBRv3 (tcp_bbr3), x86-64-v3, EEVDF, HZ=1000, -O3, and PREEMPT_DYNAMIC";

  nixConfig = {
    extra-substituters = [ "https://cachyoskernel-bbr3-v3.cachix.org" ];
    extra-trusted-public-keys = [ "cachyoskernel-bbr3-v3.cachix.org-1:Q3mylku1OfgfK2qQtLSQMOz5DmiQKQomteH7FujeqH0=" ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";
  };

  outputs = { self, nixpkgs, nix-cachyos-kernel, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ nix-cachyos-kernel.overlays.pinned ];
      };

      customKernel = pkgs.cachyosKernels.linux-cachyos-server.override {
        processorOpt = "x86_64-v3";
        bbr3 = false;
        ccHarder = true;
        lto = "none";
        cpusched = "eevdf";
        tickrate = "idle";
        hzTicks = "1000";
        preemptType = "full";
        hugepage = "madvise";

        structuredExtraConfig =
          let
            inherit (pkgs.lib) mkForce;
          in
          with pkgs.lib.kernel; {
            TCP_CONG_ADVANCED = mkForce yes;
            TCP_CONG_CUBIC = mkForce module;
            DEFAULT_CUBIC = mkForce no;
            TCP_CONG_BBR = mkForce module;
            TCP_CONG_BBR3 = mkForce yes;
            DEFAULT_BBR3 = mkForce yes;
            DEFAULT_TCP_CONG = mkForce (freeform "bbr3");

            NET_SCH_FQ_CODEL = mkForce module;
            NET_SCH_FQ = mkForce yes;
            DEFAULT_FQ_CODEL = mkForce no;
            DEFAULT_FQ = mkForce yes;

            MQ_IOSCHED_DEADLINE = mkForce yes;
          };
      };

      kernelPackages = pkgs.linuxKernel.packagesFor customKernel;
    in
    {
      packages.${system} = {
        default = kernelPackages.kernel;
        kernel = kernelPackages.kernel;
        inherit kernelPackages;
      };

      nixosModules.default = { pkgs, ... }: {
        boot.kernelPackages = self.packages.${pkgs.stdenv.hostPlatform.system}.kernelPackages;
        boot.kernelModules = [ ];

        boot.kernel.sysctl = {
          "net.core.default_qdisc" = "fq";
          "net.ipv4.tcp_congestion_control" = "bbr3";
        };
      };
    };
}
