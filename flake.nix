{
  description = "verbatim";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "aarch64-darwin" "x86_64-darwin" ];
      forEach = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      # The project's tools, one list for the dev shell and the package.
      # A build that needs Apple's SDK (SwiftUI, AppKit) uses the system's
      # Xcode instead; it can't come from here, so such an app ships with
      # `make install`, not as a package.
      tools = pkgs: [ ];
    in
    {
      devShells = forEach (pkgs: {
        # NoCC keeps Nix's compiler out of the way of Xcode's.
        default = pkgs.mkShellNoCC {
          packages = tools pkgs;
          # Lets the Makefile see it already runs in this shell.
          env.DEVSHELL = "verbatim";
        };
      });

      # Only for a project delivered as a Nix package (a flake input of
      # another repo, a plugin from the store). It runs the Makefile's
      # targets; the build stays in the Makefile.
      # packages = forEach (pkgs: {
      #   default = pkgs.stdenvNoCC.mkDerivation {
      #     pname = "verbatim";
      #     # The spec sets the version (Spec defaults); read it from the
      #     # file that holds it, e.g. Cargo.toml, so it lives in one place.
      #     version = "0.1.0";
      #     src = self;
      #     nativeBuildInputs = tools pkgs;
      #     buildFlags = [ "build" ];
      #     doCheck = true;
      #     checkTarget = "test";
      #     installFlags = [ "PREFIX=$(out)" ];
      #   };
      # });
    };
}
