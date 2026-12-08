# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).

{ config, pkgs, ... }:

{
  imports =
    [ # Include the results of the hardware scan.
      ./hardware.nix
      ../../modules/common
      ../../modules/common/fonts
      ../../modules/nixos
      ../../modules/nixos/networking/nat.nix
      ../../modules/nixos/distributedBuilder
      ../../modules/nixos/gui/display_manager.nix
      ../../modules/nixos/gui/i3.nix
      ../../modules/nixos/audio
      ../../modules/nixos/remoteDesktop/xrdp.nix
      ../../modules/nixos/virtualisation/docker.nix
      ../../modules/nixos/virtualisation/qemu.nix
      ../../modules/nixos/containers/jellyfin.nix
      ../../modules/nixos/containers/calibre
    ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.binfmt = {
   emulatedSystems = [ "aarch64-linux" ];
   preferStaticEmulators = true;
  };

  # Turn on graphics
  hardware.graphics.enable = true;

  networking.hostName = "forge"; # Define your hostname.
  myNetwork.externalInterface = "eno1"; # Required for containers

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.05"; # Did you read the comment?
}
