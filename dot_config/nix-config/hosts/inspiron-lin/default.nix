{ ... }:

{
  imports = [
    ./hardware-configuration.nix
  ];
  networking.hostName = "inspiron-lin";

  # 启用基于 Btrfs swapfile (/swap/swapfile) 的磁盘休眠 (Hibernate) 恢复
  boot.resumeDevice = "/dev/disk/by-uuid/b780041b-9df4-4e71-917b-bf775c68159a";
  boot.kernelParams = [
    "resume_offset=1175548"
    "pcie_aspm.policy=powersave"
  ];
}
