{
  description = "NixOS VM boundary for the testFramer rig";
  inputs.nixpkgs.url = "nixpkgs";
  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      lib = nixpkgs.lib;
      # SUT ports, one per line. Each answers on the host at guest port +
      # 10000, so the VM never collides with anything listening on the host.
      # The framer wrapper reads the same file.
      guestPorts = map lib.toInt (lib.filter (s: s != "") (lib.splitString "\n" (builtins.readFile ./ports)));
      forwards = [ { host = 2222; guest = 22; } ]
        ++ map (p: { host = p + 10000; guest = p; }) guestPorts;
      vm = self.nixosConfigurations.framer.config.system.build.vm;
      # The guest's only name server. No network uses this address. The LAN
      # block's rules send it on to the host's current resolver, so DNS works
      # when that resolver is on the LAN and follows the host to a new network.
      guestDns = "192.0.2.53";
    in {
      # The launcher. Use this rather than the bare run-framer-vm script,
      # which binds its forwards on every host address and skips the LAN block.
      packages.${system}.default = pkgs.writeShellApplication {
        name = "framer-vm";
        runtimeInputs = with pkgs; [ bash coreutils diffutils gawk gnugrep nftables passt qemu-utils ];
        text = ''
          runner=${vm}/bin/run-framer-vm
          lan_block=${./lan-block.sh}
          guest_dns=${guestDns}
          disk_mb=${toString self.nixosConfigurations.framer.config.virtualisation.diskSize}
          host_ports=${lib.concatMapStringsSep "," (f: toString f.host) forwards}
        '' + builtins.readFile ./launch.sh;
      };

      nixosConfigurations.framer = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          "${nixpkgs}/nixos/modules/virtualisation/qemu-vm.nix"
          ({ pkgs, ... }: {
            system.stateVersion = "26.05";
            networking.hostName = "framer";
            nixpkgs.config.allowUnfree = true;
            nix.settings.experimental-features = [ "nix-command" "flakes" ];
            nix.settings.trusted-users = [ "framer" ];

            virtualisation = {
              # Sized for the gaming PC, where WSL sees 47 GiB and 12 cores.
              # The VM gets 40 GiB and 10 cores, which leaves about 7 GiB and
              # 2 cores for the host's own Claude sessions and nix builds.
              # Free page reporting (below) hands idle memory back.
              memorySize = 40960;
              cores = 10;
              # Pre-warm filled 40 GB before its checks were done: 19 GB of
              # Nix store, 13 GB of images, 5.5 GB of package caches. The
              # launcher grows an existing image to this size, and the guest
              # grows its filesystem to match at boot.
              diskSize = 81920;
              graphics = false;
              docker.enable = true;
              # The writable Nix store layer lives on the disk image. On the
              # default tmpfs it took RAM (1.1 GB for one JDK) and emptied on
              # every boot, so devbox packages had to download again.
              writableStoreUseTmpfs = false;
              # passt instead of QEMU's default user networking. With
              # --no-map-gw the guest can't reach services that listen only
              # on the host's loopback. The default backend lets 10.0.2.2
              # reach them. --dns hands the guest guestDns over DHCP in place
              # of the host's resolvers, which the LAN block would refuse.
              qemu.networkingOptions = lib.mkForce [
                "-device virtio-net-pci,netdev=n0"
                ("-netdev passt,id=n0,path=${pkgs.passt}/bin/passt,param=--no-map-gw,param=--dns,param=${guestDns}"
                  + lib.concatMapStrings (f: ",param=-t,param=${toString f.host}:${toString f.guest}") forwards)
              ];
              # Pages the guest frees go back to the host. Without this the
              # VM kept every page it had touched until it shut down.
              qemu.options = [ "-device virtio-balloon-pci,free-page-reporting=on" ];
              fileSystems."/".autoResize = true;
            };

            # Tools that SUT builds download, such as Mill's native launcher,
            # the Zulu JDK Mill fetches and the Node inside each Playwright
            # binding, name /lib64/ld-linux-x86-64.so.2 as their loader.
            # NixOS's stub refused all three on 2026-11-26. The host runs
            # nix-ld with the default libraries, so this matches it.
            programs.nix-ld.enable = true;

            # Claude Code's first-run screens. Nothing else writes managed
            # settings, so the bypass warning stays skipped there whatever
            # plugin installs do to the user file.
            environment.etc."claude-code/managed-settings.json".text =
              builtins.toJSON { skipDangerousModePermissionPrompt = true; };
            # The theme picker and security notes show until onboarding is
            # marked done in ~/.claude.json. Set it at boot, only if unset,
            # so a choice made later in the VM stands.
            systemd.services.framer-claude-onboarding = {
              wantedBy = [ "multi-user.target" ];
              path = [ pkgs.jq pkgs.coreutils ];
              serviceConfig = { Type = "oneshot"; User = "framer"; };
              script = ''
                umask 077
                f=/home/framer/.claude.json
                [ -s "$f" ] || echo '{}' > "$f"
                jq '.hasCompletedOnboarding //= true | .theme //= "dark"' "$f" > "$f.new"
                mv "$f.new" "$f"
              '';
            };

            # Each inode the guest caches from the shared Nix store holds an
            # fd in virtiofsd on the host. On 2026-12-06 it ran out of fds
            # and ssh failed. The script drops the cache past 150,000, checked
            # every 5 s. A one-minute timer was too slow: a find over the
            # store reached 523,656 of the 524,288 fds within 60 s.
            systemd.services.framer-virtiofs-trim = {
              wantedBy = [ "multi-user.target" ];
              path = [ pkgs.gawk pkgs.coreutils ];
              serviceConfig = { Restart = "always"; RestartSec = 5; };
              script = "while :; do ${pkgs.bash}/bin/bash ${./virtiofs-trim.sh}; sleep 5; done";
            };

            # The guest firewall dropped every forwarded port but 22, so SUT
            # pages never reached the host. Open the ones in ./ports.
            networking.firewall.allowedTCPPorts = guestPorts;

            services.openssh = {
              enable = true;
              settings.PasswordAuthentication = false;
            };
            users.users.framer = {
              isNormalUser = true;
              extraGroups = [ "wheel" "docker" ];
              openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIILopqsfmT84Ya5xL3Ryy+3QIKq9XHnZZNyEUWQFuC9v framer-vm" ];
            };
            security.sudo.wheelNeedsPassword = false;

            # The VM has no GitHub key, so SSH-style GitHub URLs (a SUT given
            # as git@github.com:..., or its submodules) fetch over https.
            programs.git = {
              enable = true;
              config.url."https://github.com/".insteadOf = [ "git@github.com:" "ssh://git@github.com/" ];
            };
            # Terminals like kitty or ghostty send a TERM the base system
            # doesn't know.
            environment.enableAllTerminfo = true;

            # nftables lets prewarm.sh turn the network off for its offline
            # check without cutting the SSH session that drives it.
            environment.systemPackages = with pkgs; [
              git devbox docker-compose claude-code beads curl jq htop nftables
              # VS Code's Python Environments extension wants a Python on PATH, even
              # when the working repo has its own .venv.
              python3
            ];
          })
        ];
      };
    };
}
