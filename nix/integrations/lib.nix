# Typed, omission-aware declarations shared by mod integrations.
{ lib }:
let
  inherit (lib) types;
  minecraft = import ../minecraft-options.nix { inherit lib; };
  entry = path: key: type: description: {
    inherit
      path
      key
      type
      description
      ;
    encode = lib.id;
  };
  boolean =
    path: key: description:
    entry path key types.bool description;
  binding = name: key: {
    path = [ name ];
    key = "key_${key}";
    type = minecraft.inputType;
    description = "Input for ${key}. Use a full key.keyboard.* or key.mouse.* identifier; null unbinds it.";
    encode = value: if value == null then "key.keyboard.unknown" else value;
  };
  declaredType =
    entries:
    types.submodule (
      { config, options, ... }: {
        options =
          lib.foldl' lib.recursiveUpdate
            {
              _serialized = lib.mkOption {
                type = types.attrsOf types.anything;
                internal = true;
                readOnly = true;
                description = "Explicitly declared values encoded for the reconciler.";
              };
            }
            (
              map (
                item:
                lib.setAttrByPath item.path (
                  lib.mkOption {
                    inherit (item) type;
                    description = "${item.description} Omit to leave unmanaged.";
                    defaultText = lib.literalExpression "unmanaged";
                  }
                )
              ) entries
            );
        config._serialized = lib.foldl' lib.recursiveUpdate { } (
          lib.concatMap (
            item:
            lib.optional (lib.getAttrFromPath item.path options).isDefined (
              lib.setAttrByPath (if builtins.isList item.key then item.key else [ item.key ]) (
                item.encode (lib.getAttrFromPath item.path config)
              )
            )
          ) entries
        );
      }
    );
  merge =
    context: left: right:
    lib.foldlAttrs (
      acc: key: value:
      if !(builtins.hasAttr key acc) then
        acc // { ${key} = value; }
      else if builtins.isAttrs acc.${key} && builtins.isAttrs value then
        acc // { ${key} = merge "${context}.${key}" acc.${key} value; }
      else
        throw "nixrinth: duplicate ${context} key: ${key}"
    ) left right;
in
{
  inherit
    entry
    boolean
    binding
    declaredType
    merge
    ;
}
