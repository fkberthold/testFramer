{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/55ba7f49ef2962b42cbd126522b7df5f95037679";
  outputs = { nixpkgs, ... }:
    let pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in {
      packages.x86_64-linux.default =
        pkgs.dotnetCorePackages.combinePackages [ pkgs.dotnet-sdk_10 pkgs.dotnet-sdk ];
    };
}
