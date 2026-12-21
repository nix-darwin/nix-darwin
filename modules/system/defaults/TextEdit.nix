{ lib, ... }:

with lib;

{
  options = {

    system.defaults.TextEdit.RichText = mkOption {
      type = types.nullOr types.bool;
      default = null;
      description = ''
        Whether TextEdit opens documents in rich text mode. The default is true.
      '';
    };

    system.defaults.TextEdit.PlainTextEncoding = mkOption {
      type = types.nullOr types.int;
      default = null;
      description = ''
        Encoding used when opening plain text documents. Values are macOS
        `NSStringEncoding` values; common examples are 1 (ASCII), 4 (UTF-8),
        5 (ISO Latin 1), 10 (Unicode/UTF-16) and 30 (Mac OS Roman).
      '';
    };

    system.defaults.TextEdit.PlainTextEncodingForWrite = mkOption {
      type = types.nullOr types.int;
      default = null;
      description = ''
        Encoding used when saving plain text documents. Values are macOS
        `NSStringEncoding` values; common examples are 1 (ASCII), 4 (UTF-8),
        5 (ISO Latin 1), 10 (Unicode/UTF-16) and 30 (Mac OS Roman).
      '';
    };
  };
}
