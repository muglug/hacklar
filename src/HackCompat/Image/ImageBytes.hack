namespace HackCompat\Image;

use namespace HH\Lib\{C, Str};

// Facts about encoded image bytes: the MIME type finfo reports, the size
// getimagesizefromstring() reads (which has no Hack declaration) and the
// JPEG EXIF orientation.
final abstract class ImageBytes {
    // The MIME type of the bytes, as finfo's buffer() reports it. The
    // libmagic bundled with HHVM predates HEIC, AVIF and JPEG XL, so when it
    // names no image type the ISOBMFF brand and JPEG XL signatures are read
    // by hand.
    public static function mimeType(string $contents): string {
        $type = (new \finfo(\FILEINFO_MIME_TYPE))->buffer($contents);
        if (Str\starts_with($type, 'image/')) {
            return $type;
        }

        return self::sniff($contents) ?? $type;
    }

    // The MIME type of HEIC, HEIF, AVIF or JPEG XL bytes, or null.
    private static function sniff(string $contents): ?string {
        if (
            Str\starts_with($contents, "\xFF\x0A") ||
            Str\starts_with($contents, "\x00\x00\x00\x0CJXL \x0D\x0A\x87\x0A")
        ) {
            return 'image/jxl';
        }

        if (Str\slice($contents, 4, 4) !== 'ftyp') {
            return null;
        }

        switch (Str\slice($contents, 8, 4)) {
            case 'heic':
            case 'heix':
            case 'hevc':
            case 'hevx':
            case 'heim':
            case 'heis':
                return 'image/heic';
            case 'mif1':
            case 'msf1':
                return 'image/heif';
            case 'avif':
            case 'avis':
                return 'image/avif';
            default:
                return null;
        }
    }

    // The width, height and IMAGETYPE_* constant of the image, or null when
    // PHP's native reader cannot read it.
    public static function size(string $contents): ?(int, int, int) {
        $path = \tempnam(\sys_get_temp_dir() as string, 'image');
        if (!($path is string)) {
            return null;
        }

        try {
            \file_put_contents($path, $contents);
            $_info = null;
            $size = \getimagesize($path, inout $_info);
        } finally {
            \unlink($path);
        }

        if (!($size is KeyedContainer<_, _>)) {
            return null;
        }
        $size = dict($size);

        $width = $size[0] ?? null;
        $height = $size[1] ?? null;
        $type = $size[2] ?? null;

        return $width is int && $height is int && $type is int
            ? tuple($width, $height, $type)
            : null;
    }

    // The EXIF orientation (1 to 8) of JPEG bytes, or 1 when there is none.
    public static function jpegOrientation(string $contents): int {
        $length = Str\length($contents);
        if ($length < 4 || Str\slice($contents, 0, 2) !== "\xFF\xD8") {
            return 1;
        }

        $offset = 2;
        while ($offset + 4 <= $length) {
            if (\ord($contents[$offset]) !== 0xFF) {
                return 1;
            }
            $marker = \ord($contents[$offset + 1]);
            if ($marker === 0xDA || $marker === 0xD9) {
                return 1;
            }
            $size = self::uint16($contents, $offset + 2, true);
            if (
                $marker === 0xE1 &&
                Str\slice($contents, $offset + 4, 6) === "Exif\x00\x00"
            ) {
                return self::tiffOrientation(
                    Str\slice($contents, $offset + 10, $size - 8),
                );
            }
            $offset += 2 + $size;
        }

        return 1;
    }

    // The orientation tag of an EXIF TIFF block, or 1.
    private static function tiffOrientation(string $tiff): int {
        if (Str\length($tiff) < 8) {
            return 1;
        }
        $order = Str\slice($tiff, 0, 2);
        if ($order !== 'II' && $order !== 'MM') {
            return 1;
        }
        $bigEndian = $order === 'MM';
        $ifd = self::uint32($tiff, 4, $bigEndian);
        if ($ifd + 2 > Str\length($tiff)) {
            return 1;
        }
        $entries = self::uint16($tiff, $ifd, $bigEndian);
        for ($i = 0; $i < $entries; $i++) {
            $entry = $ifd + 2 + $i * 12;
            if ($entry + 12 > Str\length($tiff)) {
                return 1;
            }
            if (self::uint16($tiff, $entry, $bigEndian) === 0x0112) {
                $value = self::uint16($tiff, $entry + 8, $bigEndian);

                return C\contains(vec[1, 2, 3, 4, 5, 6, 7, 8], $value)
                    ? $value
                    : 1;
            }
        }

        return 1;
    }

    // A 16-bit unsigned integer at the offset.
    private static function uint16(
        string $bytes,
        int $offset,
        bool $bigEndian,
    ): int {
        if ($offset + 2 > Str\length($bytes)) {
            return 0;
        }
        $a = \ord($bytes[$offset]);
        $b = \ord($bytes[$offset + 1]);

        return $bigEndian ? ($a << 8) | $b : ($b << 8) | $a;
    }

    // A 32-bit unsigned integer at the offset.
    private static function uint32(
        string $bytes,
        int $offset,
        bool $bigEndian,
    ): int {
        $high = self::uint16($bytes, $offset, $bigEndian);
        $low = self::uint16($bytes, $offset + 2, $bigEndian);

        return $bigEndian ? ($high << 16) | $low : ($low << 16) | $high;
    }
}
