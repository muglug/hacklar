namespace Illuminate\Http\Testing;

use namespace HH\Lib\C;
use type HackCompat\Mime\MimeTypes;

// Laravel's MimeType helper over the port of Symfony's MIME table.
final class MimeType {
    private static ?MimeTypes $mime = null;

    public static function getMimeTypes(): MimeTypes {
        $mime = self::$mime ?? new MimeTypes();
        self::$mime = $mime;
        return $mime;
    }

    // The MIME type for a file name's extension.
    public static function from(string $filename): string {
        return self::get(\pathinfo($filename, \PATHINFO_EXTENSION) as string);
    }

    // The MIME type for an extension, or application/octet-stream.
    public static function get(string $extension): string {
        return C\first(self::getMimeTypes()->getMimeTypes($extension)) ??
            'application/octet-stream';
    }

    // The first extension for a MIME type.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function search(string $mimeType): ?string {
        return C\first(self::getMimeTypes()->getExtensions($mimeType));
    }
}
