# Hardware configuration for `chariot`.
{
  config,
  lib,
  modulesPath,
  ...
}:

{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules = [
    "xhci_pci"
    "ahci"
    "nvme"
    "usb_storage"
    "usbhid"
    "sd_mod"
  ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ "kvm-intel" ];
  boot.extraModulePackages = [ ];

  # Disposable OS disk: nvme-Samsung_SSD_980_1TB_S649NU0WC39402M.
  # UUIDs match the existing NixOS installation; do not format the 4 TB disk.
  fileSystems."/" = {
    device = "/dev/disk/by-uuid/3738e8c9-7d4d-48e7-b3fb-eed13bc37947";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/BDC8-D5B3";
    fsType = "vfat";
    options = [
      "fmask=0077"
      "dmask=0077"
    ];
  };

  # This is the persistent 4 TB disk. A missing disk must stop boot rather than
  # let stateful services write into an unmounted directory on the root disk.
  fileSystems."/mnt/data" = {
    device = "/dev/disk/by-uuid/22c39105-5af0-4ffc-916a-40e3855a9214";
    fsType = "ext4";
    neededForBoot = true;
  };

  swapDevices = [
    {
      device = "/dev/disk/by-uuid/b32f8423-376a-4850-b5d4-471741b33201";
    }
  ];

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
