namespace HackCompat\Uri;

use namespace HH\Lib\Regex;

/**
 * League\Uri\Encoder's component encoding, which ParsedUri applies as
 * League's Uri does: characters a component may hold as they are (RFC
 * 3986 unreserved and sub-delims, plus the component's own delimiters)
 * and existing percent-encodings are kept; every other byte, and a "%"
 * that does not start a percent-encoding, is percent-encoded.
 */
abstract final class Encoder {
    // The user part of user info: no ":" or "@".
    public static function encodeUser(string $user): string {
        return Regex\replace_with(
            $user,
            re"/[^A-Za-z0-9_\-.~!$&'()*+,;=%]+|%(?![A-Fa-f0-9]{2})/",
            $match ==> \rawurlencode($match[0]),
        );
    }

    // The password part of user info, which may hold ":".
    public static function encodePassword(string $password): string {
        return Regex\replace_with(
            $password,
            re"/[^A-Za-z0-9_\-.~!$&'()*+,;=:%]+|%(?![A-Fa-f0-9]{2})/",
            $match ==> \rawurlencode($match[0]),
        );
    }

    public static function encodePath(string $path): string {
        return Regex\replace_with(
            $path,
            re"/[^A-Za-z0-9_\-.~!$&'()*+,;=:@\/%]+|%(?![A-Fa-f0-9]{2})/",
            $match ==> \rawurlencode($match[0]),
        );
    }

    public static function encodeQueryOrFragment(string $component): string {
        return Regex\replace_with(
            $component,
            re"/[^A-Za-z0-9_\-.~!$&'()*+,;=:@\/?%]+|%(?![A-Fa-f0-9]{2})/",
            $match ==> \rawurlencode($match[0]),
        );
    }
}
