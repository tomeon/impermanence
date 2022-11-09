{ pkgs
, lib
, name
, config
, homeDir
, usersOpts ? false  # Are the options used as users.<username> submodule options?
, user               # Default user name
, group              # Default user group
}:
let
  inherit (lib)
    mkOption
    mkDefault
    mkIf
    types
    mapAttrs
    optionals
    optionalAttrs
    mkRemovedOptionModule
    const
    ;

  inherit (pkgs.callPackage ./lib.nix { })
    concatPaths
    coercedToDir
    coercedToFile
    ;

  inherit (types)
    bool
    listOf
    submodule
    nullOr
    path
    enum
    str
    nonEmptyStr
    unspecified
    ;

  defaultPerms = {
    mode = "0755";
    inherit user group;
  };

  commonOpts = { pathType }: common: {
    options = {
      persistentStoragePath = mkOption {
        type = path;
        default = config.persistentStoragePath;
        defaultText = "environment.persistence.‹name›.persistentStoragePath";
        description = ''
          The path to persistent storage where the real
          file or directory should be stored.
        '';
      };
      home = mkOption {
        type = nullOr path;
        default = null;
        internal = true;
        description = ''
          The path to the home directory the file or
          directory is placed within.
        '';
      };
      enableDebugging = mkOption {
        type = bool;
        default = config.enableDebugging;
        defaultText = "environment.persistence.‹name›.enableDebugging";
        internal = true;
        description = ''
          Enable debug trace output when running
          scripts. You only need to enable this if asked
          to.
        '';
      };
      assertions = mkOption {
        type = listOf unspecified;
        internal = true;
        default = [ ];
      };
      prefix = mkOption {
        # *not* path -- permit stuff that does not start with "/"
        type = nonEmptyStr;
        internal = true;
        default = "/";
        description = ''
          Path fragment prepended to {option}`${pathType}` when
          expanding it relative to
          {option}`persistentStorageDirectory` and `/`.  Exists to
          support the implicit home directory that appears before
          user file and directory specifications.
        '';
      };
      relpath = mkOption {
        # *not* path -- permit stuff that does not start with "/"
        type = nonEmptyStr;
        internal = true;
        default = concatPaths [ common.config.prefix common.config.${pathType} ];
        description = ''
          The file path relative to {option}`persistentStoragePath`
          and `/`.
        '';
      };
      source = mkOption {
        type = path;
        internal = true;
        default = concatPaths [ common.config.persistentStoragePath common.config.relpath ];
        description = ''
          The fully-qualified and normalized path rooted in
          {option}`persistentStoragePath`.  That is, given
          {option}`persistentStoragePath` "/foo/bar",
          {option}`prefix` "bazz/quux", and {option}`${pathType}`
          "arr/iffic", {option}source` will be
          "/foo/bar/bazz/quux/arr/iffic".
        '';
      };
      destination = mkOption {
        type = path;
        internal = true;
        default = concatPaths [ "/" common.config.relpath ];
        description = ''
          The fully-qualified and normalized path rooted in `/`.
          That is, given {option}`prefix` "bazz/quux" and
          {option}`${pathType}` "arr/iffic", {option}`destination`
          will be "/bazz/quux/arr/iffic".
        '';
      };
    };
  };
  dirPermsOpts = { internal ? false }: {
    options = {
      user = mkOption {
        inherit internal;
        type = str;
        description = ''
          If the directory doesn't exist in persistent
          storage it will be created and owned by the user
          specified by this option.
        '';
      };
      group = mkOption {
        inherit internal;
        type = nullOr str;
        description = ''
          If the directory doesn't exist in persistent
          storage it will be created and owned by the
          group specified by this option.
        '';
      };
      mode = mkOption {
        inherit internal;
        type = str;
        example = "0700";
        description = ''
          If the directory doesn't exist in persistent
          storage it will be created with the mode
          specified by this option.
        '';
      };
    };
  };
  fileOpts = {
    imports = [ (commonOpts { pathType = "file"; }) ];
    options = {
      file = mkOption {
        type = nonEmptyStr;
        description = ''
          The path to the file.
        '';
      };
      parentDirectory = mkOption {
        description = "Options pertaining to this file's parent directory";
        default = { };
        type = submodule (dirOpts { internal = true; });
      };
      method = mkOption {
        type = enum [ "auto" "symlink" ];
        default = "auto";
        description = ''
          The method used to link to the target file.
          `auto' will almost always do the right thing,
          thus you should only set this if the default
          doesn't work.
        '';
      };
    };
  };
  dirOpts = { internal ? false }: {
    imports = [
      (commonOpts { pathType = "directory"; })
      (dirPermsOpts { })
    ];
    options = {
      directory = mkOption {
        inherit internal;
        type = nonEmptyStr;
        description = ''
          The path to the directory.
        '';
      };
      hideMount = mkOption {
        inherit internal;
        type = bool;
        default = config.hideMounts;
        defaultText = "environment.persistence.‹name›.hideMounts";
        example = true;
        description = ''
          Whether to hide bind mounts from showing up as
          mounted drives.
        '';
      };
      allowTrash = mkOption {
        inherit internal;
        type = bool;
        default = config.allowTrash;
        defaultText = "environment.persistence.‹name›.allowTrash";
        example = true;
        description = ''
          Whether to allow newer GIO-based applications to trash files.
        '';
      };
      defaultPerms = mkOption {
        type = submodule (dirPermsOpts { internal = true; });
        default = { };
        description = ''
          The default permissions at the level the directory
          resides. This used when creating its parent directories,
          giving them reasonable default permissions unaffected by
          the directory's own.
        '';
      };
    };
  };
  homeConfig = mkIf (homeDir != null) {
    home = homeDir;
    prefix = homeDir;
  };
  file = submodule [
    fileOpts
    homeConfig
    {
      parentDirectory = mapAttrs (const mkDefault) defaultPerms;
    }
    ({ config, ... }: {
      parentDirectory = {
        directory = dirOf config.file;
        inherit (config) persistentStoragePath home prefix;
        defaultPerms = mapAttrs (const mkDefault) defaultPerms;
      };
    })
  ];
  dir = submodule [
    (dirOpts { })
    {
      imports = [
        (mkRemovedOptionModule
          [ "method" ]
          ''
            ▹ persistence."${name}":
                As real bind mounts are now used instead of bindfs, changing the directory linking
                method is deprecated.
          '')
      ];
    }
    homeConfig
    {
      defaultPerms = mkDefault defaultPerms;
    }
    (mapAttrs (const mkDefault) defaultPerms)
  ];

in
{
  imports = optionals (!usersOpts) [
    (mkRemovedOptionModule
      [ "allowOther" ]
      ''
        ▹ persistence."${name}":
            As real bind mounts are now used instead of bindfs, `allowOther' is no longer needed.
      '')
    (mkRemovedOptionModule
      [ "removePrefixDirectory" ]
      ''
        ▹ persistence."${name}":
            The use of prefix directories is deprecated and the functionality has been removed.
            If you depend on this functionality, use the `home-manager-v1' branch.
      '')
    (mkRemovedOptionModule
      [ "defaultDirectoryMethod" ]
      ''
        ▹ persistence."${name}":
            As real bind mounts are now used instead of bindfs, changing the default directory linking
            method is deprecated.
      '')
  ] ++ (optionals usersOpts [
    (mkRemovedOptionModule
      [ "home" ]
      ''
        ▹ persistence."${name}":
            The home directory is now automatically deduced, rendering this option useless.
      '')
  ]);
  options =
    {
      files = mkOption {
        type = listOf (coercedToFile file);
        default = [ ];
        example = [
          "/etc/machine-id"
          "/etc/nix/id_rsa"
        ];
        description = ''
          Files that should be stored in persistent storage.
        '';
      };

      directories = mkOption {
        type = listOf (coercedToDir dir);
        default = [ ];
        example = [
          "/var/log"
          "/var/lib/bluetooth"
          "/var/lib/nixos"
          "/var/lib/systemd/coredump"
          "/etc/NetworkManager/system-connections"
        ];
        description = ''
          Directories to bind mount to persistent storage.
        '';
      };

      assertions = mkOption {
        type = listOf unspecified;
        internal = true;
        default = [ ];
      };
    } //
    optionalAttrs (!usersOpts)
      {
        enable = mkOption {
          type = bool;
          default = true;
          description = "Whether to enable this persistent storage location.";
        };

        persistentStoragePath = mkOption {
          type = path;
          default = name;
          defaultText = "‹name›";
          description = ''
            The path to persistent storage where the real
            files and directories should be stored.
          '';
        };

        hideMounts = mkOption {
          type = bool;
          default = false;
          example = true;
          description = ''
            Whether to hide bind mounts from showing up as mounted drives.
          '';
        };

        allowTrash = mkOption {
          type = bool;
          default = false;
          example = true;
          description = ''
            Whether to allow newer GIO-based applications to trash files.
          '';
        };

        enableDebugging = mkOption {
          type = bool;
          default = false;
          internal = true;
          description = ''
            Enable debug trace output when running
            scripts. You only need to enable this if asked
            to.
          '';
        };

        enableWarnings = mkOption {
          type = bool;
          default = true;
          description = ''
            Enable non-critical warnings.
          '';
        };
      };
}
