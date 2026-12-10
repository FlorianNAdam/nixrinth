# Shared keyboard/mouse hotkey encoding for MaLiLib 0.30.3 (Minecraft 26.3).
# KeybindMulti stores an ordered, comma-separated list of ScanCodes names.
{ lib }:
let
  inherit (lib) types;
  inherit (import ./lib.nix { inherit lib; }) entry;
  keyType = types.enum (
    lib.stringToCharacters "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    ++ lib.genList (n: "F${toString (n + 1)}") 24
    ++ lib.genList (n: "KP_${toString n}") 10
    ++ [
      "RETURN"
      "ESCAPE"
      "BACKSPACE"
      "TAB"
      "SPACE"
      "MINUS"
      "EQUALS"
      "LEFT_BRACKET"
      "RIGHT_BRACKET"
      "BACKSLASH"
      "NON_US_HASH"
      "SEMICOLON"
      "APOSTROPHE"
      "GRAVE"
      "COMMA"
      "PERIOD"
      "SLASH"
      "CAPS_LOCK"
      "PRINT_SCREEN"
      "SCROLL_LOCK"
      "PAUSE"
      "INSERT"
      "HOME"
      "PAGE_UP"
      "DELETE"
      "END"
      "PAGE_DOWN"
      "RIGHT"
      "LEFT"
      "DOWN"
      "UP"
      "NUM_LOCK"
      "KP_DIVIDE"
      "KP_MULTIPLY"
      "KP_MINUS"
      "KP_PLUS"
      "KP_ENTER"
      "KP_PERIOD"
      "KP_EQUALS"
      "KP_COMMA"
      "NON_US_BACKSLASH"
      "APPLICATION"
      "LEFT_CONTROL"
      "LEFT_SHIFT"
      "LEFT_ALT"
      "LEFT_GUI"
      "RIGHT_CONTROL"
      "RIGHT_SHIFT"
      "RIGHT_ALT"
      "RIGHT_GUI"
      "MOUSE_LEFT"
      "MOUSE_RIGHT"
      "MOUSE_MIDDLE"
      "MOUSE_BACK"
      "MOUSE_FORWARD"
      "MOUSE_EXTRA_3"
      "MOUSE_EXTRA_4"
      "MOUSE_EXTRA_5"
    ]
  );
  validChord = keys: keys != [ ] && builtins.length keys == builtins.length (lib.unique keys);
  keybindingType = types.nullOr (
    types.either keyType (types.addCheck (types.listOf keyType) validChord)
  );
  encode =
    value:
    let
      keys = if builtins.isList value then value else [ value ];
    in
    if value == null then
      { keys = ""; }
    else if !validChord keys then
      throw "nixrinth: MaLiLib key chords must be nonempty and contain distinct keys; use null to unbind"
    else
      { keys = lib.concatStringsSep "," keys; };
in
{
  inherit keyType keybindingType;
  binding =
    path: key: description:
    (entry path key keybindingType
      "${description} Use a MaLiLib key name such as L, an ordered chord such as [ LEFT_SHIFT L ], or null to unbind. Existing hotkey behavior settings are preserved."
    )
    // {
      inherit encode;
    };
}
